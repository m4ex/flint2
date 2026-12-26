local mac_pattern = '^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$'

local function number(s)
  assert(s and #s <= 20 and s:match('^%d+$'), 'invalid nlbw counter')
  return tonumber(s)
end

local function aggregate(lines)
  local columns, devices = {}, {}
  for line in lines do
    local fields = {}
    for field in (line .. '\t'):gmatch('([^\t]*)\t') do
      fields[#fields + 1] = field:match('^"(.*)"$') or field
    end
    if not columns.mac then
      for i, name in ipairs(fields) do
        assert(not columns[name], 'duplicate nlbw column')
        columns[name] = i
      end
      assert(columns.mac and columns.family and columns.rx_bytes and columns.tx_bytes
        and columns.conns, 'invalid nlbw header')
    else
      local mac, family = fields[columns.mac], fields[columns.family]
      assert(mac and mac:match(mac_pattern) and (family == '4' or family == '6'), 'invalid nlbw key')
      mac = mac:lower()
      devices[mac] = devices[mac] or {}
      local sum = devices[mac][family] or { rx = 0, tx = 0, conns = 0 }
      sum.rx = sum.rx + number(fields[columns.rx_bytes])
      sum.tx = sum.tx + number(fields[columns.tx_bytes])
      sum.conns = sum.conns + number(fields[columns.conns])
      devices[mac][family] = sum
    end
  end
  assert(columns.mac, 'missing nlbw output')
  return devices
end

local function snapshot()
  -- Lua 5.1 popen cannot reliably report a failed command after partial output.
  local n = require('nixio')
  local socket = require('socket')
  local gettime = socket.gettime
  local reader, writer = n.pipe()
  assert(reader, 'nlbw pipe failed')
  local pid = n.fork()
  if pid == 0 then
    reader:close()
    if n.dup(writer, n.stdout) then
      writer:close()
      n.exec('/usr/sbin/nlbw', '-c', 'csv')
    end
    os.exit(127)
  end
  writer:close()
  if not pid then reader:close(); error('nlbw fork failed') end

  local deadline = gettime() + 4
  local fds = {{ fd = reader, events = n.poll_flags('in') }}
  local pending = ''
  local function line()
    while true do
      local pos = pending:find('\n', 1, true)
      if pos then
        local row = pending:sub(1, pos - 1)
        pending = pending:sub(pos + 1)
        return row
      end
      assert(#pending < 8192, 'oversized nlbw row')
      local ms = math.floor((deadline - gettime()) * 1000)
      assert(ms > 0 and n.poll(fds, ms), 'nlbw poll failed or timed out')
      local chunk = assert(reader:read(4096), 'nlbw read failed')
      if chunk == '' then
        assert(pending == '', 'truncated nlbw row')
        return nil
      end
      pending = pending .. chunk
    end
  end
  local ok, devices = pcall(aggregate, line)
  reader:close()
  -- EOF alone does not guarantee that the child has exited.
  local child, status, code = n.waitpid(pid, 'nohang')
  while child == false and ok and gettime() < deadline do
    socket.sleep(0.01)
    child, status, code = n.waitpid(pid, 'nohang')
  end
  if child == false then
    n.kill(pid, 9)
    n.waitpid(pid)
    error(ok and 'nlbw exit timed out' or devices)
  end
  assert(ok, devices)
  assert(child == pid and status == 'exited' and code == 0, 'nlbw command failed')
  return devices
end

local function hostnames()
  local names = {}
  local function add(mac, name)
    if mac and mac:match(mac_pattern) and type(name) == 'string' and name ~= '' and name ~= '*' then
      mac = mac:lower()
      names[mac] = names[mac] or name
    end
  end
  local conn = require('ubus').connect(nil, 1)
  if conn then
    local ok, result = pcall(conn.call, conn, 'uci', 'get', { config = 'dhcp', type = 'host' })
    conn:close()
    if ok and type(result) == 'table' then
      for _, host in pairs(result.values or {}) do
        local macs = type(host.mac) == 'table' and host.mac or {host.mac}
        for _, entry in ipairs(macs) do
          for mac in entry:gmatch('%S+') do add(mac, host.name) end
        end
      end
    end
  end
  local leases = io.open('/tmp/dhcp.leases')
  if leases then
    for line in leases:lines() do
      add(line:match('^%d+%s+(%S+)%s+%S+%s+(%S+)'))
    end
    leases:close()
  end
  return names
end

local function scrape()
  local devices = snapshot()
  if not next(devices) then return end
  local names = hostnames()
  local rx = metric('nlbwmon_receive_bytes_total', 'counter')
  local tx = metric('nlbwmon_transmit_bytes_total', 'counter')
  local conns = metric('nlbwmon_connections_total', 'counter')
  local info = metric('nlbwmon_device_info', 'gauge')
  for mac, families in pairs(devices) do
    -- The exporter writes label values verbatim.
    local name = (names[mac] or mac):gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n')
    info({ mac = mac, hostname = name }, 1)
    for family, sum in pairs(families) do
      local labels = { mac = mac, family = family }
      rx(labels, sum.rx)
      tx(labels, sum.tx)
      conns(labels, sum.conns)
    end
  end
end

return { scrape = scrape }
