package zxc

import (
	"bytes"
	"testing"
)

// ledRecords is pin_gen_led_records of the reference tests: records of
// stride bytes of noise, each led by a low-entropy byte. Half the 16-byte
// rows start with 11 bytes of an earlier one, lead bytes included: the
// distance is a whole number of rows and of lead cycles. seed is that of
// pin_rand, a splitmix64 generator.
func ledRecords(n, stride int, seed uint64) []byte {
	rng := seed
	rand32 := func() uint32 {
		rng += 0x9E3779B97F4A7C15
		z := rng
		z = (z ^ z>>30) * 0xBF58476D1CE4E5B9
		z = (z ^ z>>27) * 0x94D049BB133111EB
		return uint32((z ^ z>>31) >> 32)
	}
	lead := [3]byte{0x40, 0x20, 0x02}
	dist := 48 * stride
	buf := make([]byte, n)
	for i := range buf {
		switch {
		case i >= dist && (i/16)%2 == 0 && i%16 < 11:
			buf[i] = buf[i-dist]
		case i%stride == 0:
			buf[i] = lead[(i/stride)%3]
		default:
			buf[i] = byte(rand32())
		}
	}
	return buf
}

// TestCompressRecordData follows test_encoder_record_data of the reference
// library (PR #685, v1.1.0): with literals priced on a constant stride,
// levels 6 and 7 saw only the lead bytes of such records, rejected the
// short matches and stored the block raw. Every byte is priced now, and the
// block shrinks by a sixth at least.
func TestCompressRecordData(t *testing.T) {
	const n = 512 << 10
	for _, stride := range []int{3, 16, 43, 128, 129} {
		src := ledRecords(n, stride, 0x5A58432D50494E32)
		for level := 6; level <= 7; level++ {
			c, err := Compress(src, WithLevel(level), WithParallel(1))
			if err != nil {
				t.Fatalf("stride %d, level %d: %v", stride, level, err)
			}
			back, err := Decompress(c)
			if err != nil || !bytes.Equal(back, src) {
				t.Fatalf("stride %d, level %d: round trip: %v", stride, level, err)
			}
			if len(c) > n-n/6 {
				t.Errorf("stride %d, level %d: %d of %d bytes", stride, level, len(c), n)
			}
		}
	}
}
