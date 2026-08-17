# Cache Module Documentation

## Overview

The cache module provides API response caching for the ZebraIPTV app. It implements an in-memory cache with expiration support, enabling faster data loading and offline functionality.

## Architecture

The cache module follows Clean Architecture principles:

```
shared/src/commonMain/kotlin/ir/zebraiptv/cache/
├── Cache.kt                    # Cache interface
├── CacheEntry.kt              # Cache entry with expiration
├── MemoryCache.kt             # In-memory cache implementation
├── CacheConfig.kt             # Cache configuration
├── CacheKey.kt                # Cache key generation utilities
├── CacheManager.kt            # Cache management utilities
└── di/
    └── CacheModule.kt         # Dependency injection module
```

## Features

### ✅ Implemented

1. **In-Memory Cache**
   - Thread-safe implementation using Mutex
   - Automatic expiration handling
   - LRU-like eviction when cache is full
   - Configurable cache size limits

2. **Cache Expiration**
   - Per-entry expiration times
   - Automatic eviction of expired entries
   - Configurable expiration times per data type

3. **Offline Support**
   - Serves stale cache when network fails (if enabled)
   - Graceful fallback to cached data

4. **Cache Management**
   - Invalidate specific cache types
   - Clear all cache
   - Get cache statistics

5. **Integration**
   - Integrated into HomeRepository
   - Automatic caching of API responses
   - Cache-first strategy with API fallback

## Usage

### Basic Usage

The cache is automatically integrated into `HomeRepository`. No additional code is needed - it works transparently.

### Cache Configuration

```kotlin
val cacheConfig = CacheConfig(
    defaultExpirationSeconds = 3600,        // 1 hour
    homeSectionsExpirationSeconds = 1800,   // 30 minutes
    collectionContentExpirationSeconds = 3600, // 1 hour
    maxCacheSize = 100,
    enabled = true,
    enableOfflineMode = true
)
```

### Cache Invalidation

```kotlin
val cacheManager: CacheManager = get() // From DI

// Invalidate all home sections
cacheManager.invalidateHomeSections()

// Invalidate specific collection
cacheManager.invalidateCollection("category_vod_123")

// Clear all cache
cacheManager.clearAll()

// Evict expired entries
cacheManager.evictExpired()
```

### Cache Statistics

```kotlin
val stats = cacheManager.getStats()
println("Total entries: ${stats.totalEntries}")
println("Home sections: ${stats.homeSectionsEntries}")
println("Collection content: ${stats.collectionContentEntries}")
```

## Cache Strategy

### Cache-First with API Fallback

1. **Check cache first** - If valid cached data exists, return immediately
2. **Fetch from API** - If cache miss or expired, fetch from API
3. **Cache the result** - Store API response in cache with expiration
4. **Offline fallback** - If API fails and offline mode enabled, return stale cache

### Expiration Times

- **Home Sections**: 30 minutes (frequently updated)
- **Collection Content**: 1 hour (less frequently updated)
- **Default**: 1 hour

## Cache Keys

Cache keys are generated using `CacheKey` utility:

- `home_sections` - Home sections (page 1)
- `home_sections_page_2` - Home sections (page 2)
- `home_sections_url_<hash>` - Home sections by URL
- `collection_content_<key>_page_1` - Collection content
- `collection_content_url_<hash>` - Collection content by URL

## Thread Safety

The cache implementation is fully thread-safe:
- Uses `Mutex` for synchronization
- All operations are atomic
- Safe for concurrent access from multiple coroutines

## Performance

- **Cache hit**: < 1ms (in-memory lookup)
- **Cache miss**: Normal API call time
- **Memory usage**: Configurable (default: 100 entries max)

## Future Enhancements

Potential future improvements:

1. **Disk Cache** - Persist cache to disk for app restarts
2. **Cache Warming** - Pre-load frequently accessed data
3. **Smart Prefetching** - Predict and cache likely-to-be-accessed data
4. **Cache Compression** - Reduce memory usage for large responses
5. **Analytics** - Track cache hit/miss rates

## Integration Status

✅ Cache module created
✅ Integrated into HomeRepository
✅ Added to DIHelper
✅ Offline support implemented
✅ Cache invalidation utilities added

## Testing

To test the cache:

1. Load home sections - should cache the response
2. Load again immediately - should return from cache (fast)
3. Wait for expiration - should fetch from API again
4. Disable network - should return stale cache (if offline mode enabled)
