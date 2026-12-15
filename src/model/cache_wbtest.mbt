///|
test "a table with a key gets read-through, invalidate and evict" {
  let out = generate_cached(
    @api.parse(
      (
        #|service greet {
        #|    @handler ping
        #|    get /ping
        #|}
        #|
        #|type User {
        #|    id: int64 `json:"id"`
        #|    name: string `json:"name"`
        #|}
      ),
    ),
  )
  // the port is generic, so a cache holds records and nothing is serialised
  assert_eq(has(out, "pub(all) struct Cache[T] {"), true)
  assert_eq(
    has(out, "pub fn[T] memory_cache(cap? : Int64 = 1024L) -> Cache[T] {"),
    true,
  )
  assert_eq(has(out, "@moonkart.lru_cache(cap~)"), true)
  assert_eq(has(out, "pub(all) suberror CacheError {"), true)
  // one key function per table, named after the table
  assert_eq(has(out, "pub fn user_cache_key(id : Int64) -> String {"), true)
  assert_eq(has(out, "\"users:\" + id.to_string()"), true)
  // read-through: a failed read is a miss, a hit skips the loader
  assert_eq(has(out, "pub fn user_find_cached("), true)
  assert_eq(has(out, "cache : Cache[User],"), true)
  assert_eq(has(out, "load : (Int64) -> User? raise CacheError,"), true)
  assert_eq(
    has(out, "let hit : User? = (cache.get)(key) catch { _ => None }"),
    true,
  )
  // write and delete go through, then drop the cached copy
  assert_eq(has(out, "pub fn user_write_cached("), true)
  assert_eq(has(out, "pub fn user_evict_cached("), true)
  assert_eq(has(out, "save(record)"), true)
  assert_eq(has(out, "remove(id)"), true)
  // the write path drops the key of the record it just wrote, the evict path the one
  // it just deleted
  assert_eq(has(out, "(cache.del)(user_cache_key(record.id))"), true)
  assert_eq(has(out, "(cache.del)(user_cache_key(id))"), true)
}

///|
test "a table whose fields are all lists has no key, so no layer" {
  let out = generate_cached(
    @api.parse(
      (
        #|service blobs {
        #|    @handler ping
        #|    get /ping
        #|}
        #|
        #|type Blob {
        #|    parts: [][]byte `json:"parts"`
        #|}
      ),
    ),
  )
  assert_eq(has(out, "pub(all) struct Cache[T] {"), true)
  assert_eq(has(out, "blob_find_cached"), false)
}

///|
test "the file is named after the service, and an empty spec says so" {
  assert_eq(cache_file_name("greet"), "greet_cache.mbt")
  assert_eq(cache_file_name(""), "model_cache.mbt")
  let empty = generate_cached(
    @api.parse(
      (
        #|service greet {
        #|    @handler ping
        #|    get /ping
        #|}
      ),
    ),
  )
  assert_eq(has(empty, "there is nothing to cache."), true)
  assert_eq(has(empty, "_cached("), false)
}

///|
test "kart_cache supports LRU eviction, TTL expiry, and cache-aside helpers" {
  let mut now = 0L
  let cache : @moonkart.Cache[String, String] = kart_cache(cap=2L, ttl_ms=50L, clock=() =>
    now)
  let mut loads = 0
  let v1 = cache_aside_find(cache, "u:1", () => {
    loads += 1
    Some("alice")
  })
  assert_eq(v1, Some("alice"))
  let v1_hit = cache_aside_find(cache, "u:1", () => {
    loads += 1
    Some("alice2")
  })
  assert_eq(v1_hit, Some("alice"))
  assert_eq(loads, 1)
  // TTL expiry triggers reload
  now = 60L
  let v1_exp = cache_aside_find(cache, "u:1", () => {
    loads += 1
    Some("alice3")
  })
  assert_eq(v1_exp, Some("alice3"))
  assert_eq(loads, 2)
  // Write-through invalidates key
  let mut saved = ""
  cache_aside_write(cache, "u:1", "alice4", v => saved = v)
  assert_eq(saved, "alice4")
  assert_eq(cache.get("u:1"), None)
  // Capacity=2 evicts LRU entry
  cache.set("u:2", "bob")
  cache.set("u:3", "carol")
  cache.set("u:4", "dave")
  assert_eq(cache.size(), 2L)
  assert_eq(cache.get("u:2"), None)
  // Evict removes explicitly
  let mut removed = false
  cache_aside_evict(cache, "u:3", () => removed = true)
  assert_eq(removed, true)
  assert_eq(cache.get("u:3"), None)
}
