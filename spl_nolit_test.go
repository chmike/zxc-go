package zxc

import (
	"encoding/binary"
	"errors"
	"testing"
)

// splSections forges the payload of one SPL block without sequences: the
// SPL header, its descriptor, the literal and token sections as given, then
// the slack.
func splSections(encLit byte, nLit uint32, lit []byte, encTok byte, tok []byte) []byte {
	p := make([]byte, lzHeaderSize)
	binary.LittleEndian.PutUint32(p[4:], nLit)
	p[8], p[9] = encLit, encTok
	if encLit != encRAW {
		p = binary.LittleEndian.AppendUint32(p, uint32(len(lit)))
	}
	if encTok == encHuffman {
		p = binary.LittleEndian.AppendUint32(p, uint32(len(tok)))
	}
	p = append(p, lit...)
	p = append(p, tok...)
	return append(p, make([]byte, litSlack)...)
}

// TestHuffmanSectionNoLiterals follows test_huffman_section_no_literals of
// the reference library (PR #703, v1.1.0): an entropy-coded literal section
// is validated even when it holds no literal, and a valid table with no
// literal stays accepted.
func TestHuffmanSectionNoLiterals(t *testing.T) {
	// Table, then one byte of code bits: 'A' = 0 and 'B' = 1 on one bit each.
	good := make([]byte, hufTableSize+1)
	good['A'/2] |= 1 << (4 * ('A' % 2))
	good['B'/2] |= 1 << (4 * ('B' % 2))
	bad := make([]byte, hufTableSize+1)
	for i := range bad[:hufTableSize] {
		bad[i] = 0xFF // every code length 15, the limit is 11
	}

	cases := []struct {
		label  string
		encLit byte
		nLit   uint32
		lit    []byte
		encTok byte
		tok    []byte
		want   error // nil: success
	}{
		{"valid table, 1 literal", encHuffman, 1, good, encRAW, nil, nil},
		{"valid table, 0 literals", encHuffman, 0, good, encRAW, nil, nil},
		{"invalid table, 1 literal", encHuffman, 1, bad, encRAW, nil, ErrCorrupt},
		{"invalid table, 0 literals", encHuffman, 0, bad, encRAW, nil, ErrCorrupt},
		{"truncated table, 0 literals", encHuffman, 0, good[:hufTableSize-1], encRAW, nil, ErrCorrupt},
		{"no table, 0 literals", encHuffman, 0, nil, encRAW, nil, ErrCorrupt},
		{"shared table, 1 literal", encHuffmanDict, 1, good[:1], encRAW, nil, ErrDictRequired},
		{"shared table, 0 literals", encHuffmanDict, 0, good[:1], encRAW, nil, ErrDictRequired},
		{"empty shared-table section, 0 literals", encHuffmanDict, 0, nil, encRAW, nil, ErrDictRequired},
		// The token section never had the shortcut: no sequence is refused.
		{"token section, valid table, 0 sequences", encRAW, 0, nil, encHuffman, good, ErrCorrupt},
	}

	content := make([]byte, 256)
	for i := range content {
		content[i] = byte(i)
	}
	raw, err := NewRawDictionary(content)
	if err != nil {
		t.Fatal(err)
	}
	decoders := []struct {
		name string
		fn   func([]byte, int, []byte, *scratch, *Dictionary) (int, error)
	}{{"fast", decodeSPL}, {"ref", decodeSPLRef}}

	const n = 4096
	// run decodes p with dict (nil: none) and returns the bytes produced.
	run := func(dec func([]byte, int, []byte, *scratch, *Dictionary) (int, error), p []byte, dict *Dictionary) (int, byte, error) {
		base := 0
		if dict != nil {
			base = len(dict.content)
		}
		out := make([]byte, base+n+wildPad)
		if dict != nil {
			copy(out, dict.content)
		}
		got, err := dec(out, base, p, &scratch{}, dict)
		return got, out[base], err
	}

	// Without a dictionary, then with a raw one (content, no shared table).
	for _, dict := range []*Dictionary{nil, raw} {
		for _, c := range cases {
			p := splSections(c.encLit, c.nLit, c.lit, c.encTok, c.tok)
			for _, d := range decoders {
				got, first, err := run(d.fn, p, dict)
				switch {
				case c.want != nil && !errors.Is(err, c.want):
					t.Errorf("%s (dict %v, %s): got %v, want %v", c.label, dict != nil, d.name, err, c.want)
				case c.want == nil && (err != nil || got != int(c.nLit) || (got == 1 && first != 'A')):
					t.Errorf("%s (dict %v, %s): got %d %q, %v", c.label, dict != nil, d.name, got, first, err)
				}
			}
		}
	}

	// Once the shared table is attached, both shared-table sections are valid.
	lens := unpackLengths(good)
	tree, err := buildHufTree(&lens)
	if err != nil {
		t.Fatal(err)
	}
	shared := &Dictionary{content: content, table: good[:hufTableSize], tree: tree}
	for nLit := uint32(0); nLit < 2; nLit++ {
		p := splSections(encHuffmanDict, nLit, good[hufTableSize:], encRAW, nil)
		for _, d := range decoders {
			got, first, err := run(d.fn, p, shared)
			if err != nil || got != int(nLit) || (got == 1 && first != 'A') {
				t.Errorf("shared table attached, %d literal(s), %s: got %d %q, %v", nLit, d.name, got, first, err)
			}
		}
	}
}
