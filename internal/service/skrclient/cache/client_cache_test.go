package cache_test

import (
	"testing"
	"time"

	"github.com/stretchr/testify/require"

	skrclientcache "github.com/kyma-project/lifecycle-manager/internal/service/skrclient/cache"
	"github.com/kyma-project/lifecycle-manager/pkg/util"
)

func TestService_Basic(t *testing.T) {
	svc := skrclientcache.NewService(util.TTLRange{Lower: 23 * time.Hour, Upper: 25 * time.Hour})

	require.Equal(t, 0, svc.Size(), "expected size 0")

	svc.AddClient("a", nil)
	require.Equal(t, 1, svc.Size(), "expected size 1 after add")

	require.Nil(t, svc.GetClient("a"), "expected nil client value")

	svc.AddClient("b", nil)
	require.Equal(t, 2, svc.Size(), "expected size 2 after second add")

	svc.DeleteClient("a")
	require.Equal(t, 1, svc.Size(), "expected size 1 after delete")

	require.Nil(t, svc.GetClient("a"), "expected nil for deleted key")
}
