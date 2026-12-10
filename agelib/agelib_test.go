package agelib

import (
	"bytes"
	"compress/zlib"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	testkit "c2sp.org/CCTV/age"
	"filippo.io/age"
	"filippo.io/age/armor"
)

// file is the app's side of a Source: it hands out parts of data, then fails with err if there is one.
type file struct {
	data []byte
	part int
	err  error
	read int
}

func (f *file) Next() ([]byte, error) {
	if len(f.data) == 0 {
		return nil, f.err
	}
	n := min(len(f.data), f.part)
	p := bytes.Clone(f.data[:n])
	f.data = f.data[n:]
	f.read += n
	return p, nil
}

func source(data []byte) *file { return &file{data: data, part: chunkSize} }

// output is the app's side of a Sink, which fails with err once it holds room bytes.
type output struct {
	bytes.Buffer
	room int
	err  error
}

func (o *output) Write(p []byte) error {
	if len(p) == 0 {
		return errors.New("an empty write reaches the app as null")
	}
	if o.err != nil && o.Len()+len(p) > o.room {
		return o.err
	}
	o.Buffer.Write(p)
	return nil
}

func must[T any](t *testing.T) func(T, error) T {
	return func(v T, err error) T {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
		return v
	}
}

func random(n int) []byte {
	b := make([]byte, n)
	rand.Read(b)
	return b
}

func seal(t *testing.T, plain []byte, to ...age.Recipient) []byte {
	t.Helper()
	var b bytes.Buffer
	w := must[io.WriteCloser](t)(age.Encrypt(&b, to...))
	must[int](t)(w.Write(plain))
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	return b.Bytes()
}

func armored(t *testing.T, sealed []byte) []byte {
	t.Helper()
	var b bytes.Buffer
	w := armor.NewWriter(&b)
	must[int](t)(w.Write(sealed))
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	return b.Bytes()
}

func expect(t *testing.T, name string, sealed []byte, identities string, want int, plain []byte) {
	t.Helper()
	out := &output{}
	got, err := Decrypt(source(sealed), out, identities)
	if err != nil || got != want {
		t.Errorf("%s: decrypt gave %d, %v; want %d", name, got, err, want)
	}
	if want == Opened && !bytes.Equal(out.Bytes(), plain) {
		t.Errorf("%s: wrong contents", name)
	}
	// The header alone must never be refused for a file that opens, nor let through one that fails for its header.
	checked, err := Check(source(sealed), identities)
	if err != nil || (checked != got && !(checked == Opened && got == Damaged)) {
		t.Errorf("%s: check gave %d, %v; decrypt %d", name, checked, err, got)
	}
}

func TestOfficialTestKit(t *testing.T) {
	names := must[[]string](t)(fs.Glob(testkit.Vectors, "*"))
	if len(names) < 140 {
		t.Fatalf("only %d vectors", len(names))
	}
	opened := 0
	for _, name := range names {
		vector := must[[]byte](t)(fs.ReadFile(testkit.Vectors, name))
		head, body, _ := bytes.Cut(vector, []byte("\n\n"))
		fields := map[string][]string{}
		for _, line := range strings.Split(string(head), "\n") {
			key, value, _ := strings.Cut(line, ": ")
			fields[key] = append(fields[key], value)
		}
		if fields["compressed"] != nil {
			body = must[[]byte](t)(io.ReadAll(must[io.ReadCloser](t)(zlib.NewReader(bytes.NewReader(body)))))
		}
		identities := strings.Join(fields["identity"], "\n")
		if identities == "" { // a passphrase vector: PassVault has no passphrase to give
			identities = must[string](t)(GenerateIdentity())
		}
		out := &output{}
		got, err := Decrypt(source(body), out, identities)
		if err != nil {
			t.Errorf("%s: %v", name, err)
		}
		expected := fields["expect"][0]
		var want []int
		switch {
		case name == "scrypt_and_x25519" || name == "scrypt_double":
			want = []int{Damaged}
			if checked, err := Check(source(body), identities); checked != Damaged || err != nil || out.Len() != 0 {
				t.Errorf("%s: check gave %d, %v; decrypt wrote %d bytes", name, checked, err, out.Len())
			}
		case fields["passphrase"] != nil:
			// Whatever is wrong with a passphrase file, it must not open.
			want = []int{NotAge, NoMatch, Passphrase, Damaged}
		case expected == "success":
			want = []int{Opened}
			opened++
			if sum := sha256.Sum256(out.Bytes()); hex.EncodeToString(sum[:]) != fields["payload"][0] {
				t.Errorf("%s: wrong contents", name)
			}
		case expected == "no match":
			want = []int{NoMatch}
		case expected == "HMAC failure", expected == "payload failure":
			want = []int{Damaged}
		case expected == "header failure", expected == "armor failure":
			// Not a header at all, or one with a malformed stanza or a damaged armored body.
			want = []int{NotAge, Damaged}
		default:
			t.Errorf("%s: unknown expectation %q", name, expected)
		}
		ok := false
		for _, w := range want {
			ok = ok || got == w
		}
		if !ok {
			t.Errorf("%s: got %d, expected %s", name, got, expected)
		}
	}
	if opened < 20 {
		t.Errorf("only %d vectors opened", opened)
	}
}

func TestRoundTrips(t *testing.T) {
	identity := must[string](t)(GenerateIdentity())
	recipient := must[string](t)(Recipient(identity))
	if !strings.HasPrefix(identity, "AGE-SECRET-KEY-PQ-1") || !strings.HasPrefix(recipient, "age1pq1") {
		t.Fatal("not a post-quantum key")
	}
	official := must[*age.HybridIdentity](t)(age.ParseHybridIdentity(identity))
	for _, size := range []int{0, 1, 15, 16, 17, 1000, chunkSize - 17, chunkSize - 16, chunkSize - 1, chunkSize, chunkSize + 1, 2 * chunkSize, 3*chunkSize + 5, 5 << 20} {
		plain := random(size)
		for _, part := range []int{1 << 20, chunkSize, 4096, 7} {
			if part == 7 && size > 2*chunkSize {
				continue
			}
			out := &output{}
			if err := Encrypt(&file{data: bytes.Clone(plain), part: part}, out, recipient); err != nil {
				t.Fatal(err)
			}
			// What the app writes opens with the library itself, not just with this package.
			r := must[io.Reader](t)(age.Decrypt(bytes.NewReader(out.Bytes()), official))
			if !bytes.Equal(must[[]byte](t)(io.ReadAll(r)), plain) {
				t.Errorf("%d bytes in parts of %d: wrong contents", size, part)
			}
			back := &output{}
			if got, err := Decrypt(&file{data: bytes.Clone(out.Bytes()), part: part}, back, identity); got != Opened || err != nil || !bytes.Equal(back.Bytes(), plain) {
				t.Errorf("%d bytes in parts of %d: %d, %v", size, part, got, err)
			}
		}
		expect(t, fmt.Sprint("armored ", size), armored(t, seal(t, plain, official.Recipient())), identity, Opened, plain)
	}
}

// Files the Kotlin implementation made before PassVault moved to the official library must open for good.
func TestFilesFromBeforeGo(t *testing.T) {
	dir := "../fixtures/age-before-go"
	keys := string(must[[]byte](t)(os.ReadFile(filepath.Join(dir, "keys.txt"))))
	names := must[[]string](t)(filepath.Glob(filepath.Join(dir, "*.age")))
	if len(names) != 10 {
		t.Fatalf("%d files", len(names))
	}
	for _, name := range names {
		_, size, _ := strings.Cut(strings.TrimSuffix(filepath.Base(name), ".age"), "-")
		plain := make([]byte, must[int](t)(strconv.Atoi(size)))
		for i := range plain {
			plain[i] = byte(i*31 + 7)
		}
		expect(t, name, must[[]byte](t)(os.ReadFile(name)), keys, Opened, plain)
	}
}

func TestOnlyPostQuantumKeysEncrypt(t *testing.T) {
	classic := must[*age.X25519Identity](t)(age.GenerateX25519Identity())
	for _, to := range []string{classic.Recipient().String(), classic.String(), "", "age1pq1", "ssh-ed25519 AAAA"} {
		in, out := source([]byte("secret")), &output{}
		if err := Encrypt(in, out, to); err == nil || in.read > 0 || out.Len() > 0 {
			t.Errorf("%.12q: %v, read %d, wrote %d", to, err, in.read, out.Len())
		}
	}
	if r, err := Recipient(classic.String()); err == nil {
		t.Error("gave a classic public key", r)
	}
	// It still opens files made for it.
	expect(t, "classic", seal(t, []byte("old"), classic.Recipient()), classic.String(), Opened, []byte("old"))
}

func TestOutcomes(t *testing.T) {
	pq, other := must[*age.HybridIdentity](t)(age.GenerateHybridIdentity()), must[*age.HybridIdentity](t)(age.GenerateHybridIdentity())
	classic := must[*age.X25519Identity](t)(age.GenerateX25519Identity())
	plain := random(chunkSize + 100)
	sealed := seal(t, plain, pq.Recipient())
	headerEnd := bytes.Index(sealed, []byte("\n--- ")) + 5 + 43 + 1

	expect(t, "right key among several", sealed, other.String()+"\n"+classic.String()+"\n"+pq.String(), Opened, plain)
	expect(t, "several recipients", seal(t, plain, other.Recipient(), pq.Recipient()), pq.String(), Opened, plain)
	expect(t, "other key", sealed, other.String(), NoMatch, nil)
	expect(t, "other kind of key", sealed, classic.String(), NoMatch, nil)

	scrypt := must[*age.ScryptRecipient](t)(age.NewScryptRecipient("password"))
	scrypt.SetWorkFactor(10)
	expect(t, "passphrase", seal(t, plain, scrypt), pq.String(), Passphrase, nil)
	expect(t, "armored passphrase", armored(t, seal(t, plain, scrypt)), pq.String(), Passphrase, nil)

	for name, data := range map[string]string{"empty": "", "text": "hello", "a key": pq.String(), "other version": "age-encryption.org/v2\n",
		"whitespace": strings.Repeat(" \n", 5000), "only the armor header": armor.Header, "zeros": string(make([]byte, 200000))} {
		expect(t, name, []byte(data), pq.String(), NotAge, nil)
	}

	flip := func(at int) []byte { b := bytes.Clone(sealed); b[at] ^= 1; return b }
	changedMAC := bytes.Clone(sealed)
	if changedMAC[headerEnd-10] == 'A' {
		changedMAC[headerEnd-10] = 'B'
	} else {
		changedMAC[headerEnd-10] = 'A'
	}
	expect(t, "header MAC changed", changedMAC, pq.String(), Damaged, nil)
	expect(t, "nonce changed", flip(headerEnd+1), pq.String(), Damaged, nil)
	expect(t, "first chunk changed", flip(headerEnd+100), pq.String(), Damaged, nil)
	expect(t, "last chunk changed", flip(len(sealed)-1), pq.String(), Damaged, nil)
	expect(t, "more after the end", append(bytes.Clone(sealed), 0), pq.String(), Damaged, nil)
	for _, end := range []int{headerEnd, headerEnd + 8, headerEnd + 16, headerEnd + 16 + chunkSize + 16, len(sealed) - 1} {
		expect(t, fmt.Sprint("cut at ", end), sealed[:end], pq.String(), Damaged, nil)
	}
	expect(t, "cut in the header", sealed[:headerEnd-20], pq.String(), NotAge, nil)
	text := armored(t, sealed)
	expect(t, "armored, cut", text[:len(text)-200], pq.String(), Damaged, nil)
	expect(t, "armored, changed", append(bytes.Clone(text[:len(text)-60]), append([]byte("!"), text[len(text)-59:]...)...), pq.String(), Damaged, nil)
	expect(t, "armored, whitespace around", []byte(strings.Repeat(" \r\n", 300)+string(text)+"\n \n"), pq.String(), Opened, plain)
	expect(t, "armored, CRLF", bytes.ReplaceAll(text, []byte("\n"), []byte("\r\n")), pq.String(), Opened, plain)

	for _, bad := range []string{"", "not a key", pq.String() + "x", pq.Recipient().String()} {
		if _, err := Decrypt(source(sealed), &output{}, bad); err == nil {
			t.Errorf("accepted %.12q as a key", bad)
		} else if strings.Contains(err.Error(), pq.String()[:30]) {
			t.Error("the error holds the key")
		}
	}
}

// A failure of the app's own streams (an unplugged drive, the user cancelling) must come back as that, never as a damaged file or,
// worse, as success.
func TestStreamFailures(t *testing.T) {
	identity := must[string](t)(GenerateIdentity())
	recipient := must[string](t)(Recipient(identity))
	boom := errors.New("drive unplugged")
	plain := random(3*chunkSize + 10)
	sealed := &output{}
	if err := Encrypt(source(bytes.Clone(plain)), sealed, recipient); err != nil {
		t.Fatal(err)
	}
	whole := sealed.Bytes()
	for _, at := range []int{0, 1, chunkSize, len(plain)} {
		if err := Encrypt(&file{data: bytes.Clone(plain[:at]), part: 1000, err: boom}, &output{}, recipient); !errors.Is(err, boom) {
			t.Errorf("encrypt, read fails at %d: %v", at, err)
		}
	}
	for _, room := range []int{0, 2000, chunkSize, len(whole) - 1} {
		if err := Encrypt(source(bytes.Clone(plain)), &output{room: room, err: boom}, recipient); !errors.Is(err, boom) {
			t.Errorf("encrypt, write fails at %d: %v", room, err)
		}
	}
	for _, data := range [][]byte{whole, armored(t, whole)} {
		for _, at := range []int{0, 10, 1000, 1700, chunkSize, len(data) - 1, len(data)} {
			if got, err := Decrypt(&file{data: bytes.Clone(data[:at]), part: 1000, err: boom}, &output{}, identity); !errors.Is(err, boom) {
				t.Errorf("decrypt, read fails at %d of %d: %d, %v", at, len(data), got, err)
			}
		}
		for _, at := range []int{0, 10, 1000} {
			if got, err := Check(&file{data: bytes.Clone(data[:at]), part: 1000, err: boom}, identity); !errors.Is(err, boom) {
				t.Errorf("check, read fails at %d: %d, %v", at, got, err)
			}
		}
	}
	// Every position around the end of the header, where reading passes from the header to the contents.
	headerEnd := bytes.Index(whole, []byte("\n--- ")) + 5 + 43 + 1
	for at := headerEnd - 60; at < headerEnd+40; at++ {
		for _, part := range []int{1, 100, chunkSize} {
			if got, err := Decrypt(&file{data: bytes.Clone(whole[:at]), part: part, err: boom}, &output{}, identity); !errors.Is(err, boom) {
				t.Errorf("decrypt, read fails at %d in parts of %d: %d, %v", at, part, got, err)
			}
			if got, err := Check(&file{data: bytes.Clone(whole[:at]), part: part, err: boom}, identity); !errors.Is(err, boom) && !(got == Opened && err == nil && at >= headerEnd) {
				t.Errorf("check, read fails at %d in parts of %d: %d, %v", at, part, got, err)
			}
		}
	}
	for _, room := range []int{0, chunkSize, len(plain) - 1} {
		if got, err := Decrypt(source(bytes.Clone(whole)), &output{room: room, err: boom}, identity); !errors.Is(err, boom) {
			t.Errorf("decrypt, write fails at %d: %d, %v", room, got, err)
		}
	}
}

type panicking struct{}

func (panicking) Next() ([]byte, error) { panic("bug") }
func (panicking) Write([]byte) error    { panic("bug") }

func TestPanicsBecomeErrors(t *testing.T) {
	identity := must[string](t)(GenerateIdentity())
	recipient := must[string](t)(Recipient(identity))
	if Encrypt(panicking{}, &output{}, recipient) == nil || Encrypt(source([]byte("x")), panicking{}, recipient) == nil {
		t.Error("encrypt")
	}
	if _, err := Decrypt(panicking{}, &output{}, identity); err == nil {
		t.Error("decrypt")
	}
	if _, err := Check(panicking{}, identity); err == nil {
		t.Error("check")
	}
}

// Checking a file must not read all of it.
func TestCheckReadsOnlyTheHeader(t *testing.T) {
	pq := must[*age.HybridIdentity](t)(age.GenerateHybridIdentity())
	sealed := seal(t, random(4<<20), pq.Recipient())
	for _, data := range [][]byte{sealed, armored(t, sealed)} {
		in := source(bytes.Clone(data))
		if got, err := Check(in, pq.String()); got != Opened || err != nil || in.read > 2*chunkSize {
			t.Errorf("%d, %v, read %d", got, err, in.read)
		}
	}
}

// A provider may send only the header at first. Check needs neither payload bytes nor an EOF.
func TestCheckWithOnlyTheHeaderAvailable(t *testing.T) {
	classic := must[*age.X25519Identity](t)(age.GenerateX25519Identity())
	sealed := seal(t, random(2*chunkSize), classic.Recipient())
	headerEnd := bytes.Index(sealed, []byte("\n--- ")) + 5 + 43 + 1

	armoredFile := armored(t, sealed)
	armorHeaderEnd := len(armor.Header) + 1 + ((headerEnd+47)/48)*65 // full armor lines: 48 decoded bytes each
	for _, data := range [][]byte{sealed[:headerEnd], armoredFile[:armorHeaderEnd]} {
		for _, part := range []int{1, 11, chunkSize} {
			in := &file{data: data, part: part, err: errors.New("provider has only sent the header")}
			if got, err := Check(in, classic.String()); got != Opened || err != nil {
				t.Errorf("header (%d bytes, in parts of %d): got %d, %v", len(data), part, got, err)
			}
		}
	}
}

type sourceFunc func() ([]byte, error)

func (f sourceFunc) Next() ([]byte, error) { return f() }

func TestCheckWipesTheUnreadPart(t *testing.T) {
	key := must[*age.X25519Identity](t)(age.GenerateX25519Identity())
	part := seal(t, random(32*1024), key.Recipient())
	src := sourceFunc(func() ([]byte, error) { return part, nil })
	if got, err := Check(src, key.String()); got != Opened || err != nil {
		t.Fatalf("check gave %d, %v", got, err)
	}
	if !bytes.Equal(part, make([]byte, len(part))) {
		t.Fatal("the source part still holds unread bytes")
	}
}

func TestMixedPassphraseStanzasAreRejectedBeforeUnwrap(t *testing.T) {
	ids := fileIdentities{age.NewInjectedFileKeyIdentity(random(16))}
	stanzas := []*age.Stanza{{Type: "X25519"}, {Type: "scrypt"}}
	if key, err := ids.Unwrap(stanzas); err == nil || key != nil {
		t.Fatal("a mixed header reached a vault identity")
	}
}

func TestLongExteriorArmorWhitespace(t *testing.T) {
	key := must[*age.HybridIdentity](t)(age.GenerateHybridIdentity())
	plain := random(chunkSize + 17)
	sealed := seal(t, plain, key.Recipient())
	text := armored(t, sealed)
	prefix := []byte(strings.Repeat(" ", 2*chunkSize) + "\r\n\t")
	tail := []byte(strings.Repeat(" ", 2*chunkSize) + "\r\n")
	padded := bytes.Join([][]byte{prefix, text, tail}, nil)
	expect(t, "with exterior whitespace", padded, key.String(), Opened, plain)
	expect(t, "with non-whitespace after a long tail", append(bytes.Clone(padded), '!'), key.String(), Damaged, nil)
	expect(t, "with whitespace before a binary header", append([]byte(" \n"), sealed...), key.String(), NotAge, nil)
}

// Whatever the bytes, an answer and no panic; and a changed file never opens to other contents.
func FuzzDecrypt(f *testing.F) {
	keys, err := os.ReadFile("../fixtures/age-before-go/keys.txt")
	if err != nil {
		f.Fatal(err)
	}
	for _, name := range []string{"pq-1000", "classic-1000", "classic-0"} {
		b, err := os.ReadFile("../fixtures/age-before-go/" + name + ".age")
		if err != nil {
			f.Fatal(err)
		}
		f.Add(b)
	}
	f.Fuzz(func(t *testing.T, data []byte) {
		out := &output{}
		got, err := Decrypt(source(bytes.Clone(data)), out, string(keys))
		if err != nil {
			t.Fatal(err)
		}
		if got == Opened {
			for i, b := range out.Bytes() {
				if b != byte(i*31+7) {
					t.Fatal("opened to other contents")
				}
			}
		}
	})
}
