package util

import (
	"crypto/rand"
	"math/big"
	"time"
)

type TTLRange struct {
	Lower time.Duration
	Upper time.Duration
}

func (r TTLRange) Random() time.Duration {
	// crypto/rand.Int panics on a non-positive bound, so an empty or inverted range yields a fixed TTL.
	if r.Upper <= r.Lower {
		return r.Lower
	}
	offset, _ := rand.Int(rand.Reader, big.NewInt(int64(r.Upper-r.Lower)))
	return r.Lower + time.Duration(offset.Int64())
}
