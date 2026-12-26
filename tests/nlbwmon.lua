local scrape = dofile('packages/prometheus-node-exporter-lua-nlbwmon/files/nlbwmon.lua').scrape
local a, b, c = 'aa:00:00:00:00:01', 'bb:00:00:00:00:02', 'cc:00:00:00:00:03'
local header = '"mac"\t"proto"\t"family"\t"ip"\t"tx_bytes"\t"conns"\t"rx_bytes"\t"layer7"\n'
local row = '"' .. a .. '"\t"TCP"\t4\t"192.0.2.1"\t2\t1\t10\n'
local hosts = {{mac = {a:upper()}, name = 'tv"1'}, {mac = b, name = '*'}}
local function close() end
package.loaded.ubus = { connect = function()
  if hosts then return {close = close, call = function() return {values = hosts} end} end
end }
io.open = function(path)
  assert(path == '/tmp/dhcp.leases')
  local leases = '0 '..a..' 192.0.2.1 old *\n0 '..b..' 192.0.2.2 phone *\n0 '..c..' 192.0.2.3 * *'
  return {close = close, lines = function() return leases:gmatch('[^\n]+') end}
end

local data, status, killed, waited, samples
local now = 0
package.loaded.socket = {gettime = function() return now end, sleep = function(s) now = now + s end}
package.loaded.nixio = {
  pipe = function()
    local function read()
      local chunk = data:sub(1, 23)
      data = data:sub(24)
      return chunk
    end
    return {read = read, close = close}, {close = close}
  end,
  fork = function() return 42 end,
  poll_flags = function() return 1 end,
  poll = function() return status ~= 'timeout' end,
  kill = function() killed = true end,
  waitpid = function(pid, flag)
    if not killed and (status == 'timeout' or status == 'hung') then
      assert(flag == 'nohang')
      return false
    end
    waited = true
    return pid, 'exited', status
  end
}
function metric(name, kind)
  return function(labels, value)
    local key = labels.mac .. (labels.family or '')
    samples[key] = samples[key] or {}
    assert(not samples[key][name], 'duplicate ' .. name)
    if name == 'nlbwmon_device_info' then
      assert(kind == 'gauge' and value == 1 and not labels.family)
      value = assert(labels.hostname)
    else
      assert(kind == 'counter' and labels.family and not labels.hostname)
    end
    samples[key][name] = value
  end
end
local function run(csv, exit, failure)
  data, status, killed, waited, samples = csv, exit or 0, false, false, {}
  local ok, err = pcall(scrape)
  assert(waited and ok == not failure, err or 'unexpected scrape result')
  if failure then assert(not next(samples)) end
end

run(header .. row .. a:upper()..'\tUDP\t4\t192.0.2.2\t5\t3\t40\t"dns"\n'
  ..a..'\tTCP\t6\t2001:db8::1\t1\t1\t9\n'
  ..b..'\tTCP\t4\t192.0.2.4\t0\t1\t3\n'..c..'\t\t4\t192.0.2.3\t0\t1\t3\n')
local v4 = samples[a..'4']
assert(v4.nlbwmon_receive_bytes_total == 50 and v4.nlbwmon_transmit_bytes_total == 7)
assert(v4.nlbwmon_connections_total == 4 and samples[a..'6'].nlbwmon_receive_bytes_total == 9)
assert(samples[a].nlbwmon_device_info == 'tv\\"1')
assert(samples[b].nlbwmon_device_info == 'phone' and samples[c].nlbwmon_device_info == c)
hosts = nil
run(header .. row)
assert(samples[a..'4'].nlbwmon_receive_bytes_total == 10 and not samples[a..'6'])
assert(samples[a].nlbwmon_device_info == 'old' and not samples[b])
run(header)
assert(not next(samples))
run(header .. row, 1, true)
run('', 127, true)
run('mac\tfamily\n', 0, true)
run(header .. row .. row:gsub('10', '-1'), 0, true)
run(header .. row, 'timeout', true)
assert(killed)
run(header .. row, 'hung', true)
assert(killed and now >= 4 and now < 4.1)
run(header .. row)
print('nlbwmon tests passed')
