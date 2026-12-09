// Command age-compare checks PassVault's age implementation (Age.kt) against the official Go library. AgeCompareTest runs it:
//
//	age-compare generate DIR SEED COUNT  writes files.bin: about COUNT age files, most of them malformed, each with what the
//	                                     official library makes of it; and keys.bin: new keys with a file encrypted to each
//	age-compare verify DIR               opens every file PassVault encrypted (passvault.bin) with the official library
//
// SEED picks the malformations. The keys and the encryption are random every time, so AgeCompareTest keeps any file the two
// disagree on. Headers get a correct MAC after they are malformed: otherwise both sides would reject them all for the MAC, and
// differences in how they read a header would never show.
package main

import (
	"bufio"
	"bytes"
	"crypto/hkdf"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"io"
	mathrand "math/rand"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"filippo.io/age"
	"filippo.io/age/armor"
	"golang.org/x/crypto/chacha20poly1305"
)

const chunk = 64 * 1024

var rng *mathrand.Rand

func must[T any](v T, err error) T {
	check(err)
	return v
}

func check(err error) {
	if err != nil {
		fmt.Fprintln(os.Stderr, "age-compare:", err)
		os.Exit(1)
	}
}

func random(n int) []byte {
	b := make([]byte, n)
	rand.Read(b)
	return b
}

// Records are length-prefixed, big-endian, as Java's DataInputStream reads them.
func writeRecord(w io.Writer, b []byte) {
	check(binary.Write(w, binary.BigEndian, uint32(len(b))))
	must(w.Write(b))
}

func readRecord(r io.Reader) ([]byte, bool) {
	var n uint32
	if err := binary.Read(r, binary.BigEndian, &n); err == io.EOF {
		return nil, false
	} else {
		check(err)
	}
	b := make([]byte, n)
	must(io.ReadFull(r, b))
	return b, true
}

// open decrypts a binary or armored file with the official library.
func open(file []byte, ids ...age.Identity) ([]byte, error) {
	var src io.Reader = bytes.NewReader(file)
	if bytes.HasPrefix(bytes.TrimLeft(file, " \t\r\n"), []byte("-----BEGIN")) {
		src = armor.NewReader(src)
	}
	r, err := age.Decrypt(src, ids...)
	if err != nil {
		return nil, err
	}
	return io.ReadAll(r)
}

func stanza(kind string, args []string, body []byte) string {
	s := "-> " + strings.Join(append([]string{kind}, args...), " ") + "\n"
	b := base64.RawStdEncoding.EncodeToString(body)
	for len(b) >= 64 {
		s += b[:64] + "\n"
		b = b[64:]
	}
	return s + b + "\n"
}

// unknownStanza is for a recipient type neither side knows, which both must skip.
func unknownStanza() string {
	var args []string
	for range 1 + rng.Intn(4) {
		arg := make([]byte, 1+rng.Intn(12))
		for i := range arg {
			arg[i] = byte(0x21 + rng.Intn(94))
		}
		args = append(args, string(arg))
	}
	sizes := []int{0, 1, 2, 3, 16, 32, 47, 48, 49, 95, 96, 97, 500}
	return stanza(args[0], args[1:], random(sizes[rng.Intn(len(sizes))]))
}

var oddities = []string{" ", "  ", "\t", "\r", "\r\n", "\n", "\n\n", "=", "==", "-", "---", "->", "-> ", "A", "B", "/", "+",
	"\x00", "\x7f", "\x80", "é", "X25519", "mlkem768x25519"}

// mutate makes n small changes: bytes dropped or replaced, oddities inserted (also right at the end of a line), lines
// dropped or doubled.
func mutate(s string, n int) string {
	b := []byte(s)
	insert := func(at int) {
		odd := oddities[rng.Intn(len(oddities))]
		b = append(b[:at:at], append([]byte(odd), b[at:]...)...)
	}
	for range n {
		if len(b) < 3 {
			break
		}
		at := rng.Intn(len(b))
		switch rng.Intn(5) {
		case 0:
			b = append(b[:at:at], b[at+1:]...)
		case 1:
			insert(at)
		case 2:
			b[at] = byte(rng.Intn(256))
		case 3:
			if end := bytes.IndexByte(b[at:], '\n'); end >= 0 {
				insert(at + end)
			}
		case 4:
			lines := bytes.SplitAfter(b, []byte("\n"))
			i := rng.Intn(len(lines))
			var out []byte
			for j, line := range lines {
				if j != i {
					out = append(out, line...)
				} else if at%2 == 0 {
					out = append(append(out, line...), line...)
				}
			}
			b = out
		}
	}
	return string(b)
}

type damage int

const (
	intact damage = iota
	noFinalFlag
	extraFinalChunk
	truncated
	trailingBytes
	damages
)

// payload encrypts size random bytes under fileKey, with one kind of damage.
func payload(fileKey []byte, size int, d damage) []byte {
	plain, nonce := random(size), random(16)
	aead := must(chacha20poly1305.New(must(hkdf.Key(sha256.New, fileKey, nonce, "payload", 32))))
	out := nonce
	seal := func(counter uint64, last bool, p []byte) {
		n := make([]byte, 12)
		binary.BigEndian.PutUint64(n[3:], counter)
		if last {
			n[11] = 1
		}
		out = aead.Seal(out, n, p, nil)
	}
	for counter := uint64(0); ; counter++ {
		n := min(len(plain), chunk)
		last := n == len(plain)
		seal(counter, last && d != noFinalFlag, plain[:n])
		plain = plain[n:]
		if last {
			if d == extraFinalChunk {
				seal(counter+1, true, nil)
			}
			break
		}
	}
	switch d {
	case truncated:
		out = out[:len(out)-1-rng.Intn(min(len(out)-1, 40))]
	case trailingBytes:
		out = append(out, random(1+rng.Intn(40))...)
	}
	return out
}

func payloadSize() int {
	if rng.Intn(40) == 0 {
		return []int{chunk - 1, chunk, chunk + 1, 2 * chunk}[rng.Intn(4)]
	}
	return rng.Intn(200)
}

// build makes a file for one of the recipients, with extra stanzas and mutations in its header.
func build(recipients []age.Recipient, mutations, extra, size int, d damage) []byte {
	fileKey := random(16)
	real := func() string {
		s := must(recipients[rng.Intn(len(recipients))].Wrap(fileKey))[0]
		return stanza(s.Type, s.Args, s.Body)
	}
	stanzas := []string{real()}
	for range extra {
		if extra < 10 && rng.Intn(6) == 0 {
			stanzas = append(stanzas, real())
		} else {
			stanzas = append(stanzas, unknownStanza())
		}
	}
	rng.Shuffle(len(stanzas), func(i, j int) { stanzas[i], stanzas[j] = stanzas[j], stanzas[i] })
	header := mutate("age-encryption.org/v1\n"+strings.Join(stanzas, ""), mutations) + "---"
	mac := hmac.New(sha256.New, must(hkdf.Key(sha256.New, fileKey, nil, "header", 32)))
	mac.Write([]byte(header))
	last := " " + base64.RawStdEncoding.EncodeToString(mac.Sum(nil)) + "\n"
	if mutations > 0 && rng.Intn(6) == 0 {
		last = mutate(last, 1)
	}
	return append([]byte(header+last), payload(fileKey, size, d)...)
}

func armored(file []byte) string {
	var b bytes.Buffer
	w := armor.NewWriter(&b)
	must(w.Write(file))
	check(w.Close())
	return b.String()
}

func create(dir, name string) (*bufio.Writer, func()) {
	f := must(os.Create(filepath.Join(dir, name)))
	w := bufio.NewWriter(f)
	return w, func() { check(w.Flush()); check(f.Close()) }
}

func generate(dir string, count int) {
	hybrid, classic := must(age.GenerateHybridIdentity()), must(age.GenerateX25519Identity())
	recipients := []age.Recipient{hybrid.Recipient(), classic.Recipient()}
	w, done := create(dir, "files.bin")
	writeRecord(w, []byte(hybrid.String()))
	writeRecord(w, []byte(classic.String()))
	emit := func(kind string, file []byte) {
		plain, err := open(file, hybrid, classic)
		writeRecord(w, []byte(kind))
		writeRecord(w, file)
		if err != nil {
			writeRecord(w, []byte("refused: "+strconv.QuoteToASCII(err.Error())))
			writeRecord(w, nil)
		} else {
			writeRecord(w, []byte("opened"))
			writeRecord(w, plain)
		}
	}
	for range count {
		switch n := rng.Intn(100); {
		case n < 5:
			emit("valid", build(recipients, 0, rng.Intn(5), payloadSize(), intact))
		case n < 55:
			emit("header", build(recipients, 1+rng.Intn(3), rng.Intn(4), rng.Intn(200), intact))
		case n < 60:
			emit("payload", build(recipients, 0, rng.Intn(2), payloadSize(), 1+damage(rng.Intn(int(damages)-1))))
		case n < 70:
			file := build(recipients, 0, rng.Intn(2), payloadSize(), intact)
			file[rng.Intn(len(file))] ^= 1 << rng.Intn(8)
			emit("bit flip", file)
		default:
			emit("armor", []byte(mutate(armored(build(recipients, 0, 0, rng.Intn(200), intact)), rng.Intn(4))))
		}
	}
	// Both sides of the official limit of 1024 stanzas, and the largest header it allows for post-quantum recipients.
	for _, extra := range []int{255, 256, 1023, 1024} {
		emit(fmt.Sprintf("%d stanzas", extra+1), build(recipients, 0, extra, 100, intact))
	}
	many := make([]age.Recipient, 1024)
	for i := range many {
		many[i] = hybrid.Recipient()
	}
	var largest bytes.Buffer
	e := must(age.Encrypt(&largest, many...))
	must(e.Write([]byte("for 1024 post-quantum recipients")))
	check(e.Close())
	emit("1024 post-quantum stanzas", largest.Bytes())
	done()

	w, done = create(dir, "keys.bin")
	for i := range max(60, count/20) {
		var id, recipient string
		var r age.Recipient
		if i%3 == 0 {
			k := must(age.GenerateX25519Identity())
			id, recipient, r = k.String(), k.Recipient().String(), k.Recipient()
		} else {
			k := must(age.GenerateHybridIdentity())
			id, recipient, r = k.String(), k.Recipient().String(), k.Recipient()
		}
		plain := random(rng.Intn(300))
		var file bytes.Buffer
		e := must(age.Encrypt(&file, r))
		must(e.Write(plain))
		check(e.Close())
		for _, b := range [][]byte{[]byte(id), []byte(recipient), plain, file.Bytes()} {
			writeRecord(w, b)
		}
	}
	done()
}

func verify(dir string) {
	r := bufio.NewReader(must(os.Open(filepath.Join(dir, "passvault.bin"))))
	n := 0
	for ; ; n++ {
		id, more := readRecord(r)
		if !more {
			break
		}
		plain, _ := readRecord(r)
		file, _ := readRecord(r)
		opened, err := open(file, must(age.ParseIdentities(bytes.NewReader(id)))...)
		if err != nil || !bytes.Equal(opened, plain) {
			check(fmt.Errorf("file %d, encrypted by PassVault, did not open correctly: %v", n, err))
		}
	}
	fmt.Println(n)
}

func main() {
	switch {
	case len(os.Args) == 5 && os.Args[1] == "generate":
		rng = mathrand.New(mathrand.NewSource(must(strconv.ParseInt(os.Args[3], 10, 64))))
		generate(os.Args[2], must(strconv.Atoi(os.Args[4])))
	case len(os.Args) == 3 && os.Args[1] == "verify":
		verify(os.Args[2])
	default:
		fmt.Fprintln(os.Stderr, "usage: age-compare generate DIR SEED COUNT | age-compare verify DIR")
		os.Exit(2)
	}
}
