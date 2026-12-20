//go:build !purego

package zxc

// haveC: the C code runs on every arm64 CPU, its instructions being those
// of ARMv8.0 with NEON, as Go itself requires.
const haveC = true
