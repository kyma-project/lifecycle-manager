package cache

import (
	"github.com/jellydator/ttlcache/v3"

	"github.com/kyma-project/lifecycle-manager/internal/service/skrclient"
	"github.com/kyma-project/lifecycle-manager/pkg/util"
)

type Service struct {
	internal *ttlcache.Cache[string, *skrclient.SKRClient]
	ttl      util.TTLRange
}

func NewService(ttl util.TTLRange) *Service {
	cache := &Service{
		internal: ttlcache.New[string, *skrclient.SKRClient](
			ttlcache.WithDisableTouchOnHit[string, *skrclient.SKRClient](),
		),
		ttl: ttl,
	}
	go cache.internal.Start()
	return cache
}

func (m *Service) GetClient(key string) *skrclient.SKRClient {
	cachedClient := m.internal.Get(key)
	if cachedClient != nil {
		return cachedClient.Value()
	}
	return nil
}

func (m *Service) AddClient(key string, value *skrclient.SKRClient) {
	m.internal.Set(key, value, m.ttl.Random())
}

func (m *Service) DeleteClient(key string) {
	m.internal.Delete(key)
}

func (m *Service) Size() int {
	return m.internal.Len()
}
