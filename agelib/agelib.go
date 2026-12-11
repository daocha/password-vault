// Package agelib is the part of age (age-encryption.org) that PassVault uses, in a form gomobile can bind for an app.
//
// It holds no cryptography and no file format code: every operation is a call to the official library, filippo.io/age, in the
// way its own command-line tool makes it. What is here only moves bytes across the language border and sorts the outcomes the
// app words differently. Updating age means raising its version in go.mod (docs/FILE-ENCRYPTION.md).
package agelib

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"io"
	"slices"
	"strings"
	"unicode"

	"filippo.io/age"
	"filippo.io/age/armor"
)

// What Check and Decrypt found. An error is something else: the app's own stream failed, or it passed a bad argument.
const (
	// Opened: the file is for one of the keys and, for Decrypt, all of it was written.
	Opened = iota
	// NotAge: it has no age header.
	NotAge
	// NoMatch: it was encrypted to other keys.
	NoMatch
	// Passphrase: it is protected with a passphrase, which PassVault does not open.
	Passphrase
	// Damaged: it has an age header, but that or the contents were changed or cut short. Decrypt may have written a part.
	Damaged
)

const chunkSize = 64 * 1024

// Source is a file being read by the app. gomobile cannot fill a byte array of the app's, so the app returns its own.
type Source interface {
	// Next returns the next part of the file, or nothing at its end.
	Next() ([]byte, error)
}

// Sink is a file being written by the app.
type Sink interface {
	Write(p []byte) error
}

// GenerateIdentity returns a new post-quantum key, as age-keygen makes it (AGE-SECRET-KEY-PQ-1…).
func GenerateIdentity() (identity string, err error) {
	defer recoverTo(&err)
	id, err := age.GenerateHybridIdentity()
	if err != nil {
		return "", err
	}
	return id.String(), nil
}

// Recipient returns the public key (age1pq1…) of a post-quantum key. A classic key is an error: PassVault only opens files with one.
func Recipient(identity string) (recipient string, err error) {
	defer recoverTo(&err)
	id, err := age.ParseHybridIdentity(identity)
	if err != nil {
		return "", err
	}
	return id.Recipient().String(), nil
}

// Encrypt encrypts src to a post-quantum public key. Any other recipient is an error, before anything is read or written.
func Encrypt(src Source, dst Sink, recipient string) (err error) {
	defer recoverTo(&err)
	to, err := age.ParseHybridRecipient(recipient)
	if err != nil {
		return err
	}
	in, out := &reader{src: src}, &writer{dst: dst}
	defer in.wipeRest()
	// Gathers the header's small writes. It only ever holds encrypted data.
	buffered := bufio.NewWriterSize(out, chunkSize)
	w, err := age.Encrypt(buffered, to)
	if err != nil {
		return err
	}
	if err := pipe(w, in); err != nil {
		return err
	}
	if err := w.Close(); err != nil {
		return err
	}
	return buffered.Flush()
}

// Check reads only the header of src and reports what Decrypt would make of it. identities has one secret key on each line.
func Check(src Source, identities string) (outcome int, err error) {
	defer recoverTo(&err)
	in := &reader{src: src}
	defer in.wipeRest()
	_, outcome, err = open(in, identities, true)
	return outcome, err
}

// Decrypt decrypts src, binary or ASCII-armored, with whichever of identities (one on each line) it was encrypted to. Each part is
// written once it is authenticated, so when the outcome is not Opened, or on an error, dst may hold the beginning of the file.
func Decrypt(src Source, dst Sink, identities string) (outcome int, err error) {
	defer recoverTo(&err)
	in, out := &reader{src: src}, &writer{dst: dst}
	defer in.wipeRest()
	r, outcome, err := open(in, identities, false)
	if err != nil || outcome != Opened {
		return outcome, err
	}
	if err := pipe(out, r); err != nil {
		if failed := errors.Join(in.err, out.err); failed != nil {
			return Damaged, failed
		}
		return Damaged, nil
	}
	return Opened, nil
}

// open reads and authenticates the header. A check does not initialize a payload reader or read the nonce.
func open(in *reader, identities string, checkOnly bool) (io.Reader, int, error) {
	ids, err := age.ParseIdentities(strings.NewReader(identities))
	if err != nil {
		return nil, NoMatch, err
	}
	src := ageInput(in, checkOnly)
	if src == nil {
		return nil, NotAge, in.err
	}
	// When decrypting, keep the original bytes consumed by ExtractHeader, including its read-ahead.
	var parsed bytes.Buffer
	headerInput := src
	if !checkOnly {
		headerInput = io.TeeReader(src, &parsed)
	}
	header, err := age.ExtractHeader(headerInput)
	if err != nil {
		return nil, NotAge, in.err
	}
	var r io.Reader
	if checkOnly {
		var key []byte
		key, err = age.DecryptHeader(header, fileIdentities(ids))
		clear(key)
	} else {
		r, err = age.Decrypt(io.MultiReader(&parsed, src), fileIdentities(ids))
	}
	if in.err != nil {
		return nil, Damaged, in.err
	}
	if noMatch := new(age.NoIdentityMatchError); errors.As(err, &noMatch) {
		if slices.Contains(noMatch.StanzaTypes, "scrypt") {
			return nil, Passphrase, nil
		}
		return nil, NoMatch, nil
	}
	if err != nil {
		return nil, Damaged, nil
	}
	return r, Opened, nil
}

// fileIdentities checks the format rule for scrypt before any vault identity can unwrap the header.
type fileIdentities []age.Identity

func (ids fileIdentities) Unwrap(stanzas []*age.Stanza) ([]byte, error) {
	if len(stanzas) > 1 {
		for _, stanza := range stanzas {
			if stanza.Type == "scrypt" {
				return nil, errors.New("an scrypt recipient must be the only one")
			}
		}
	}
	for _, id := range ids {
		key, err := id.Unwrap(stanzas)
		if !errors.Is(err, age.ErrIncorrectIdentity) {
			return key, err
		}
	}
	return nil, age.ErrIncorrectIdentity
}

// ageInput leaves binary files intact and skips exterior armor whitespace in bounded space, as earlier PassVault versions did.
func ageInput(in io.Reader, checkOnly bool) io.Reader {
	file := bufio.NewReader(in)
	skipped := false
	for {
		c, _, err := file.ReadRune()
		if err != nil {
			return nil
		}
		if unicode.IsSpace(c) {
			skipped = true
			continue
		}
		// ReadRune just succeeded, so UnreadRune leaves the stream at its first non-whitespace byte.
		_ = file.UnreadRune()
		if c == '-' {
			return armor.NewReader(&armorInput{file: file, checkOnly: checkOnly})
		}
		if skipped {
			return nil
		}
		return file
	}
}

// armorInput passes whole armor lines through unchanged. After the exact footer line, Decrypt verifies the
// rest of the stream is whitespace and gives the decoder EOF. Check has no reason to read beyond the footer.
type armorInput struct {
	file      *bufio.Reader
	checkOnly bool
	pending   []byte
	partial   bool
	footer    bool
	err       error
}

func (r *armorInput) Read(p []byte) (int, error) {
	if len(p) == 0 {
		return 0, nil
	}
	if len(r.pending) == 0 && r.err == nil {
		if r.footer {
			r.err = io.EOF
			if !r.checkOnly {
				r.err = r.readTail()
			}
		} else {
			line, err := r.file.ReadSlice('\n')
			if !r.partial && err != bufio.ErrBufferFull {
				text := bytes.TrimSuffix(bytes.TrimSuffix(line, []byte("\n")), []byte("\r"))
				r.footer = bytes.Equal(text, []byte(armor.Footer))
			}
			r.pending = line
			r.partial = err == bufio.ErrBufferFull
			if !r.partial {
				r.err = err
			}
		}
	}
	if len(r.pending) == 0 {
		return 0, r.err
	}
	n := copy(p, r.pending)
	r.pending = r.pending[n:]
	return n, nil
}

func (r *armorInput) readTail() error {
	for {
		c, _, err := r.file.ReadRune()
		if err != nil {
			return err
		}
		if !unicode.IsSpace(c) {
			return errors.New("trailing data after armored file")
		}
	}
}

// pipe is io.Copy with a buffer that is wiped afterwards, since it holds the contents of the file.
func pipe(dst io.Writer, src io.Reader) error {
	buf := make([]byte, chunkSize)
	defer clear(buf)
	_, err := io.CopyBuffer(struct{ io.Writer }{dst}, struct{ io.Reader }{src}, buf)
	return err
}

// reader is a Source as an io.Reader. err is the Source's own failure, which stays: age's errors do not always carry it.
type reader struct {
	src  Source
	rest []byte
	err  error
	end  bool
}

func (r *reader) Read(p []byte) (int, error) {
	if len(p) == 0 {
		return 0, nil
	}
	if len(r.rest) == 0 && r.err == nil && !r.end {
		r.rest, r.err = r.src.Next()
		r.end = r.err == nil && len(r.rest) == 0
	}
	if r.err != nil {
		return 0, r.err
	}
	if r.end {
		return 0, io.EOF
	}
	n := copy(p, r.rest)
	clear(r.rest[:n])
	r.rest = r.rest[n:]
	return n, nil
}

// wipeRest clears a source part that was only partly consumed, for example after a header check.
func (r *reader) wipeRest() { clear(r.rest) }

// writer is a Sink as an io.Writer.
type writer struct {
	dst Sink
	err error
}

func (w *writer) Write(p []byte) (int, error) {
	if w.err == nil && len(p) > 0 {
		w.err = w.dst.Write(p)
	}
	if w.err != nil {
		return 0, w.err
	}
	return len(p), nil
}

// recoverTo turns a panic into an error: an uncaught one would end the app's process.
func recoverTo(err *error) {
	if p := recover(); p != nil {
		*err = fmt.Errorf("age failed unexpectedly: %v", p)
	}
}
