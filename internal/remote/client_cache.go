package remote

import (
	"github.com/jellydator/ttlcache/v3"
	"sigs.k8s.io/controller-runtime/pkg/client"

	"github.com/kyma-project/lifecycle-manager/pkg/util"
)

type ClientCache struct {
	internal *ttlcache.Cache[client.ObjectKey, client.Client]
	ttl      util.TTLRange
}

func NewClientCache(ttl util.TTLRange) *ClientCache {
	cache := &ClientCache{
		internal: ttlcache.New[client.ObjectKey, client.Client](
			ttlcache.WithDisableTouchOnHit[client.ObjectKey, client.Client](),
		),
		ttl: ttl,
	}
	go cache.internal.Start()
	return cache
}

func (c *ClientCache) Get(key client.ObjectKey) client.Client {
	cachedClient := c.internal.Get(key)
	if cachedClient != nil {
		return cachedClient.Value()
	}
	return nil
}

func (c *ClientCache) Add(key client.ObjectKey, value client.Client) {
	c.internal.Set(key, value, c.ttl.Random())
}

func (c *ClientCache) Contains(key client.ObjectKey) bool {
	return c.internal.Has(key)
}

func (c *ClientCache) Delete(key client.ObjectKey) {
	c.internal.Delete(key)
}

func (c *ClientCache) Size() int {
	return c.internal.Len()
}
