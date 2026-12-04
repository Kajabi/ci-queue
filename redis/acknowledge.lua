local zset_key = KEYS[1]
local processed_key = KEYS[2]
local owners_key = KEYS[3]
local awaiting_results_key = KEYS[4] -- optional
local acknowledged_by_key = KEYS[5] -- optional, with awaiting_results_key

local test = ARGV[1]
local ttl = ARGV[2]
local worker_id = ARGV[3] -- optional, with acknowledged_by_key

redis.call('zrem', zset_key, test)
redis.call('hdel', owners_key, test)  -- Doesn't matter if it was reclaimed by another workers
local acknowledged = redis.call('sadd', processed_key, test)

redis.call('expire', processed_key, ttl)

-- The worker reports the result after acknowledging, so keep the test listed until it does:
-- the queue reads as exhausted as soon as the last test is acknowledged.
if awaiting_results_key and acknowledged == 1 then
  redis.call('sadd', awaiting_results_key, test)
  redis.call('expire', awaiting_results_key, ttl)
  -- Which worker acknowledged it, so --report can name it if the result never arrives.
  if acknowledged_by_key and worker_id then
    redis.call('hset', acknowledged_by_key, test, worker_id)
    redis.call('expire', acknowledged_by_key, ttl)
  end
end

return acknowledged
