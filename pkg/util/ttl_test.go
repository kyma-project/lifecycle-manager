package util_test

import (
	"testing"
	"time"

	"github.com/stretchr/testify/assert"

	"github.com/kyma-project/lifecycle-manager/pkg/util"
)

func TestTTLRangeRandomStaysWithinBounds(t *testing.T) {
	ttl := util.TTLRange{Lower: 23 * time.Hour, Upper: 25 * time.Hour}

	for range 1000 {
		got := ttl.Random()
		assert.GreaterOrEqual(t, got, ttl.Lower)
		assert.LessOrEqual(t, got, ttl.Upper)
	}
}

func TestTTLRangeRandomWithEqualBoundsReturnsFixedValue(t *testing.T) {
	ttl := util.TTLRange{Lower: 24 * time.Hour, Upper: 24 * time.Hour}

	assert.Equal(t, 24*time.Hour, ttl.Random())
}

func TestTTLRangeRandomWithInvertedBoundsReturnsLower(t *testing.T) {
	ttl := util.TTLRange{Lower: 25 * time.Hour, Upper: 23 * time.Hour}

	assert.Equal(t, 25*time.Hour, ttl.Random())
}
