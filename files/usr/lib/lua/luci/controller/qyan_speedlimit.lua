module("luci.controller.qyan_speedlimit", package.seeall)

local http = require "luci.http"
local uci  = require "luci.model.uci"
local sys  = require "luci.sys"
local json = require "luci.jsonc"

function index()
	entry({"admin", "qyan_devices"}, firstchild(), "Quản lý thiết bị", 25).dependent = false
	entry({"admin", "qyan_devices", "speedlimit"}, template("qyan_speedlimit/index"), "Thiết bị & Tốc độ mạng", 10).dependent = false
	entry({"admin", "qyan_devices", "api_status"}, call("api_status")).leaf = true
	entry({"admin", "qyan_devices", "api_save_global"}, call("api_save_global")).leaf = true
	entry({"admin", "qyan_devices", "api_save_device"}, call("api_save_device")).leaf = true
	entry({"admin", "qyan_devices", "api_delete_device"}, call("api_delete_device")).leaf = true
end

local function normalize_mac(mac)
	if not mac then return nil end
	mac = mac:gsub("^%s+", ""):gsub("%s+$", ""):upper()
	if mac:match("^%x%x:%x%x:%x%x:%x%x:%x%x:%x%x$") then
		return mac
	end
	return nil
end

local function sanitize_number(val, min_v, max_v, def_v)
	local n = tonumber(val)
	if not n then return def_v end
	if n < min_v then n = min_v end
	if n > max_v then n = max_v end
	return math.floor(n * 10 + 0.5) / 10
end

local function sanitize_name(name)
	if not name then return "" end
	name = name:gsub("[%c\"'`\\]", ""):gsub("^%s+", ""):gsub("%s+$", "")
	if #name > 40 then
		name = name:sub(1, 40)
	end
	return name
end

local function mac_to_section(mac_upper)
	return "dev_" .. mac_upper:lower():gsub(":", "")
end

local function collect_wifi_stations()
	local stations = {}
	local p = io.popen("ls -1 /sys/class/net 2>/dev/null")
	if not p then return stations end
	local ifaces = {}
	for line in p:lines() do
		if line:match("^wlan") or line:match("^phy") or line:match("^ra") then
			ifaces[#ifaces + 1] = line
		end
	end
	p:close()

	for _, dev in ipairs(ifaces) do
		local info = sys.exec("iwinfo " .. dev .. " info 2>/dev/null") or ""
		local band = "Wi-Fi 2.4GHz"
		local freq = tonumber(info:match("Channel:%s*%d+%s*%(([%d%.]+)%s*GHz%)"))
		if freq and freq >= 5.0 then
			band = "Wi-Fi 5GHz"
		else
			local ch = tonumber(info:match("Channel:%s*(%d+)"))
			if ch and ch > 14 then
				band = "Wi-Fi 5GHz"
			end
		end

		local assoc = sys.exec("iwinfo " .. dev .. " assoclist 2>/dev/null") or ""
		for line in assoc:gmatch("[^\r\n]+") do
			local mac_raw, sig = line:match("^(%x%x:%x%x:%x%x:%x%x:%x%x:%x%x)%s+([%-]?%d+)%s*dBm")
			local mac = normalize_mac(mac_raw)
			if mac then
				stations[mac] = {
					band = band,
					signal = tonumber(sig),
					iface = dev
				}
			end
		end
	end
	return stations
end

local function collect_dhcp_leases()
	local leases = {}
	local f = io.open("/tmp/dhcp.leases", "r")
	if not f then return leases end
	for line in f:lines() do
		local _, mac_raw, ip, host = line:match("^(%S+)%s+(%S+)%s+(%S+)%s+(%S+)")
		local mac = normalize_mac(mac_raw)
		if mac then
			if host == "*" then host = "" end
			leases[mac] = {
				ip = ip or "",
				hostname = host or ""
			}
		end
	end
	f:close()
	return leases
end

local function collect_neighbors(lan_ip)
	local neighs = {}
	local out = sys.exec("ip -4 neigh show dev br-lan 2>/dev/null") or ""
	for line in out:gmatch("[^\r\n]+") do
		local ip = line:match("^(%d+%.%d+%.%d+%.%d+)")
		local mac_raw = line:match("lladdr%s+(%x%x:%x%x:%x%x:%x%x:%x%x:%x%x)")
		local state = line:match("(%u+)%s*$") or ""
		local mac = normalize_mac(mac_raw)
		if mac and ip and ip ~= lan_ip then
			local is_online = (state == "REACHABLE" or state == "DELAY" or state == "PROBE" or state == "STALE")
			local prev = neighs[mac]
			if not prev or (is_online and not prev.online) then
				neighs[mac] = {
					ip = ip,
					state = state,
					online = is_online
				}
			end
		end
	end
	return neighs
end

function api_status()
	local cur = uci.cursor()
	local lan_ip = cur:get("network", "lan", "ipaddr") or "192.168.30.1"

	local g = {
		enabled = (cur:get("qyan_speedlimit", "global", "enabled") == "1"),
		mode    = cur:get("qyan_speedlimit", "global", "mode") or "per_device",
		dl_mbps = tonumber(cur:get("qyan_speedlimit", "global", "dl_mbps")) or 50,
		ul_mbps = tonumber(cur:get("qyan_speedlimit", "global", "ul_mbps")) or 25
	}

	local saved = {}
	cur:foreach("qyan_speedlimit", "device", function(s)
		local mac = normalize_mac(s.mac)
		if mac then
			saved[mac] = {
				name    = s.name or "",
				enabled = (s.enabled == "1"),
				blocked = (s.blocked == "1"),
				exempt  = (s.exempt == "1"),
				dl_mbps = tonumber(s.dl_mbps) or 0,
				ul_mbps = tonumber(s.ul_mbps) or 0
			}
		end
	end)

	local wifi_map  = collect_wifi_stations()
	local dhcp_map  = collect_dhcp_leases()
	local neigh_map = collect_neighbors(lan_ip)

	local all_macs = {}
	for mac in pairs(wifi_map)  do all_macs[mac] = true end
	for mac in pairs(dhcp_map)  do all_macs[mac] = true end
	for mac in pairs(neigh_map) do all_macs[mac] = true end
	for mac in pairs(saved)     do all_macs[mac] = true end

	local devices = {}
	for mac in pairs(all_macs) do
		local w = wifi_map[mac]
		local d = dhcp_map[mac]
		local n = neigh_map[mac]
		local r = saved[mac]

		local ip = (n and n.ip ~= "" and n.ip) or (d and d.ip) or ""
		local online = false
		local conn_type = "Offline"
		local signal = nil

		if w then
			online = true
			conn_type = w.band
			signal = w.signal
		elseif n and n.online then
			online = true
			conn_type = "LAN"
		end

		devices[#devices + 1] = {
			mac         = mac,
			ip          = ip,
			hostname    = (d and d.hostname) or "",
			custom_name = (r and r.name) or "",
			online      = online,
			conn_type   = conn_type,
			signal      = signal,
			has_rule    = (r ~= nil),
			enabled     = (r and r.enabled) or false,
			blocked     = (r and r.blocked) or false,
			exempt      = (r and r.exempt) or false,
			dl_mbps     = (r and r.dl_mbps) or 0,
			ul_mbps     = (r and r.ul_mbps) or 0
		}
	end

	table.sort(devices, function(a, b)
		if a.online ~= b.online then return a.online end
		if a.blocked ~= b.blocked then return a.blocked end
		if a.has_rule ~= b.has_rule then return a.has_rule end
		if a.ip ~= b.ip then return a.ip < b.ip end
		return a.mac < b.mac
	end)

	local nft_check = sys.exec("nft list table inet qyan_qos 2>/dev/null") or ""
	local nft_active = (#nft_check > 10)

	http.prepare_content("application/json")
	http.write(json.stringify({
		ok         = true,
		lan_ip     = lan_ip,
		nft_active = nft_active,
		global     = g,
		devices    = devices
	}))
end

function api_save_global()
	local enabled = (http.formvalue("enabled") == "1") and "1" or "0"
	local mode = http.formvalue("mode")
	if mode ~= "shared" and mode ~= "per_device" then
		mode = "per_device"
	end
	local dl_mbps = sanitize_number(http.formvalue("dl_mbps"), 0.5, 1000, 50)
	local ul_mbps = sanitize_number(http.formvalue("ul_mbps"), 0.5, 1000, 25)

	local cur = uci.cursor()
	if not cur:get("qyan_speedlimit", "global") then
		cur:section("qyan_speedlimit", "global", "global")
	end
	cur:set("qyan_speedlimit", "global", "enabled", enabled)
	cur:set("qyan_speedlimit", "global", "mode", mode)
	cur:set("qyan_speedlimit", "global", "dl_mbps", tostring(dl_mbps))
	cur:set("qyan_speedlimit", "global", "ul_mbps", tostring(ul_mbps))
	cur:commit("qyan_speedlimit")

	local rc = sys.call("/usr/bin/qyan-speedlimit apply >/dev/null 2>&1")
	http.prepare_content("application/json")
	http.write(json.stringify({ ok = (rc == 0), code = rc }))
end

function api_save_device()
	local mac = normalize_mac(http.formvalue("mac"))
	if not mac then
		http.prepare_content("application/json")
		http.write(json.stringify({ ok = false, error = "Địa chỉ MAC không hợp lệ (VD: AA:BB:CC:DD:EE:FF)" }))
		return
	end

	local name    = sanitize_name(http.formvalue("name"))
	local enabled = (http.formvalue("enabled") == "1") and "1" or "0"
	local blocked = (http.formvalue("blocked") == "1") and "1" or "0"
	local exempt  = (http.formvalue("exempt") == "1") and "1" or "0"
	local dl_mbps = sanitize_number(http.formvalue("dl_mbps"), 0, 1000, 0)
	local ul_mbps = sanitize_number(http.formvalue("ul_mbps"), 0, 1000, 0)

	local sec = mac_to_section(mac)
	local cur = uci.cursor()
	cur:delete("qyan_speedlimit", sec)
	cur:section("qyan_speedlimit", "device", sec, {
		mac     = mac,
		name    = name,
		enabled = enabled,
		blocked = blocked,
		exempt  = exempt,
		dl_mbps = tostring(dl_mbps),
		ul_mbps = tostring(ul_mbps)
	})
	cur:commit("qyan_speedlimit")

	local rc = sys.call("/usr/bin/qyan-speedlimit apply >/dev/null 2>&1")
	http.prepare_content("application/json")
	http.write(json.stringify({ ok = (rc == 0), code = rc, mac = mac }))
end

function api_delete_device()
	local mac = normalize_mac(http.formvalue("mac"))
	if not mac then
		http.prepare_content("application/json")
		http.write(json.stringify({ ok = false, error = "Địa chỉ MAC không hợp lệ" }))
		return
	end

	local sec = mac_to_section(mac)
	local cur = uci.cursor()
	cur:delete("qyan_speedlimit", sec)
	cur:commit("qyan_speedlimit")

	local rc = sys.call("/usr/bin/qyan-speedlimit apply >/dev/null 2>&1")
	http.prepare_content("application/json")
	http.write(json.stringify({ ok = (rc == 0), code = rc, mac = mac }))
end
