module("luci.controller.qyan_adblock", package.seeall)

local http = require "luci.http"
local uci  = require "luci.model.uci"
local sys  = require "luci.sys"
local json = require "luci.jsonc"

local WHITELIST_FILE = "/etc/adblock/adblock.whitelist"
local BLACKLIST_FILE = "/etc/adblock/adblock.blacklist"
local RUNTIME_FILE   = "/tmp/adb_runtime.json"
local REPORT_FILE    = "/tmp/adblock-Report/adb_report.json"

local ALLOWED_SOURCES = {
	reg_vn = true,
	adguard = true,
	adaway = true,
	yoyo = true,
	disconnect = true,
	oisd_basic = true,
	adguard_tracking = true,
	android_tracking = true,
	smarttv_tracking = true,
	anti_ad = true,
	stevenblack = true,
	oisd_nsfw = true
}

function index()
	entry({"admin", "qyan_adblock"}, firstchild(), "Chặn quảng cáo", 26).dependent = false
	entry({"admin", "qyan_adblock", "dashboard"}, template("qyan_adblock/index"), "Quản lý chặn quảng cáo", 10).dependent = false
	entry({"admin", "qyan_adblock", "api_status"}, call("api_status")).leaf = true
	entry({"admin", "qyan_adblock", "api_action"}, call("api_action")).leaf = true
	entry({"admin", "qyan_adblock", "api_save_config"}, call("api_save_config")).leaf = true
	entry({"admin", "qyan_adblock", "api_list"}, call("api_list")).leaf = true
	entry({"admin", "qyan_adblock", "api_report"}, call("api_report")).leaf = true
end

local function read_file(path)
	local f = io.open(path, "r")
	if not f then return nil end
	local content = f:read("*a")
	f:close()
	return content
end

local function read_domain_list(path)
	local items = {}
	local f = io.open(path, "r")
	if not f then return items end
	for line in f:lines() do
		line = line:gsub("#.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
		if line ~= "" then
			items[#items + 1] = line
		end
	end
	f:close()
	return items
end

local function write_domain_list(path, items)
	sys.call("mkdir -p /etc/adblock >/dev/null 2>&1")
	local f = io.open(path, "w")
	if not f then return false end
	for _, d in ipairs(items) do
		f:write(d .. "\n")
	end
	f:close()
	return true
end

local function sanitize_domain(dom)
	if not dom then return nil end
	dom = dom:gsub("^%s+", ""):gsub("%s+$", ""):lower()
	dom = dom:gsub("^https?://", ""):gsub("/.*$", "")
	if #dom < 3 or #dom > 253 then return nil end
	if not dom:match("^[a-z0-9][a-z0-9%.%-]*[a-z0-9]$") then return nil end
	if not dom:find("%.") then return nil end
	if dom:find("%.%.") then return nil end
	return dom
end

function api_status()
	local cur = uci.cursor()
	local enabled    = (cur:get("adblock", "global", "adb_enabled") == "1")
	local forcedns   = (cur:get("adblock", "global", "adb_forcedns") == "1")
	local safesearch = (cur:get("adblock", "global", "adb_safesearch") == "1")
	local report     = (cur:get("adblock", "global", "adb_report") == "1")

	local sources = cur:get_list("adblock", "global", "adb_sources") or {}

	local rt_status = enabled and "idle" or "disabled"
	local blocked_domains = "0"
	local last_run = "-"
	local dns_backend = "dnsmasq"
	local active_sources = {}

	local raw = read_file(RUNTIME_FILE)
	if raw and #raw > 2 then
		local parsed = json.parse(raw)
		if parsed and parsed.data then
			rt_status       = parsed.data.adblock_status or rt_status
			blocked_domains = tostring(parsed.data.blocked_domains or "0")
			last_run        = parsed.data.last_run or "-"
			dns_backend     = parsed.data.dns_backend or dns_backend
			if type(parsed.data.active_sources) == "table" then
				for _, entry in ipairs(parsed.data.active_sources) do
					if type(entry) == "table" and entry.source then
						active_sources[#active_sources + 1] = entry.source
					elseif type(entry) == "string" then
						active_sources[#active_sources + 1] = entry
					end
				end
			end
		end
	end

	-- Detect if adblock.sh is currently downloading/reloading in background
	local running = (sys.call("pgrep -f '/usr/bin/adblock.sh' >/dev/null 2>&1") == 0)
	if running then
		rt_status = "running"
	end

	http.prepare_content("application/json")
	http.write(json.stringify({
		ok = true,
		config = {
			enabled    = enabled,
			forcedns   = forcedns,
			safesearch = safesearch,
			report     = report,
			sources    = sources
		},
		runtime = {
			status          = rt_status,
			blocked_domains = blocked_domains,
			last_run        = last_run,
			dns_backend     = dns_backend,
			active_sources  = active_sources
		},
		whitelist = read_domain_list(WHITELIST_FILE),
		blacklist = read_domain_list(BLACKLIST_FILE)
	}))
end

function api_action()
	local act = http.formvalue("action") or ""
	if act == "suspend" then
		sys.call("/etc/init.d/adblock suspend >/dev/null 2>&1 &")
	elseif act == "resume" then
		sys.call("/etc/init.d/adblock resume >/dev/null 2>&1 &")
	elseif act == "reload" then
		sys.call("/etc/init.d/adblock reload >/dev/null 2>&1 &")
	elseif act == "enable" then
		local cur = uci.cursor()
		cur:set("adblock", "global", "adb_enabled", "1")
		cur:commit("adblock")
		sys.call("/etc/init.d/adblock start >/dev/null 2>&1 &")
	elseif act == "disable" then
		local cur = uci.cursor()
		cur:set("adblock", "global", "adb_enabled", "0")
		cur:commit("adblock")
		sys.call("/etc/init.d/adblock stop >/dev/null 2>&1 &")
	else
		http.prepare_content("application/json")
		http.write(json.stringify({ ok = false, error = "Hành động không hợp lệ" }))
		return
	end

	http.prepare_content("application/json")
	http.write(json.stringify({ ok = true, action = act }))
end

function api_save_config()
	local enabled    = (http.formvalue("enabled") == "1") and "1" or "0"
	local forcedns   = (http.formvalue("forcedns") == "1") and "1" or "0"
	local safesearch = (http.formvalue("safesearch") == "1") and "1" or "0"
	local report     = (http.formvalue("report") == "1") and "1" or "0"
	local raw_src    = http.formvalue("sources") or ""

	local valid_sources = {}
	local seen = {}
	for tok in raw_src:gmatch("[^,%s]+") do
		if ALLOWED_SOURCES[tok] and not seen[tok] then
			seen[tok] = true
			valid_sources[#valid_sources + 1] = tok
		end
	end

	local cur = uci.cursor()
	if not cur:get("adblock", "global") then
		cur:section("adblock", "adblock", "global")
	end
	cur:set("adblock", "global", "adb_enabled", enabled)
	cur:set("adblock", "global", "adb_forcedns", forcedns)
	cur:set("adblock", "global", "adb_safesearch", safesearch)
	cur:set("adblock", "global", "adb_report", report)
	cur:delete("adblock", "global", "adb_sources")
	if #valid_sources > 0 then
		cur:set_list("adblock", "global", "adb_sources", valid_sources)
	end
	cur:commit("adblock")

	if enabled == "1" then
		sys.call("/etc/init.d/adblock reload >/dev/null 2>&1 &")
	else
		sys.call("/etc/init.d/adblock stop >/dev/null 2>&1 &")
	end

	http.prepare_content("application/json")
	http.write(json.stringify({ ok = true, sources_count = #valid_sources }))
end

function api_list()
	local list_type = http.formvalue("list") or ""
	local op        = http.formvalue("op") or ""
	local domain    = sanitize_domain(http.formvalue("domain"))

	local path = nil
	if list_type == "whitelist" then
		path = WHITELIST_FILE
	elseif list_type == "blacklist" then
		path = BLACKLIST_FILE
	else
		http.prepare_content("application/json")
		http.write(json.stringify({ ok = false, error = "Loại danh sách không hợp lệ" }))
		return
	end

	if not domain then
		http.prepare_content("application/json")
		http.write(json.stringify({ ok = false, error = "Tên miền không hợp lệ (VD: ads.example.com)" }))
		return
	end

	local items = read_domain_list(path)
	local out = {}
	local exists = false
	for _, d in ipairs(items) do
		if d:lower() == domain then
			exists = true
			if op ~= "remove" then
				out[#out + 1] = d
			end
		else
			out[#out + 1] = d
		end
	end

	if op == "add" and not exists then
		out[#out + 1] = domain
	end

	if not write_domain_list(path, out) then
		http.prepare_content("application/json")
		http.write(json.stringify({ ok = false, error = "Không thể ghi tệp danh sách" }))
		return
	end

	local cur = uci.cursor()
	if cur:get("adblock", "global", "adb_enabled") == "1" then
		sys.call("/etc/init.d/adblock reload >/dev/null 2>&1 &")
	end

	http.prepare_content("application/json")
	http.write(json.stringify({ ok = true, domain = domain, items = out }))
end

function api_report()
	sys.call("/etc/init.d/adblock report json >/dev/null 2>&1")
	local raw = read_file(REPORT_FILE)
	local data = raw and json.parse(raw) or nil

	local total = 0
	local blocked = 0
	local percent = "0%"
	local blocked_domains = {}
	local seen = {}

	if data and data.data then
		local d = data.data
		total   = tonumber(d.total) or 0
		blocked = tonumber(d.blocked) or 0
		percent = tostring(d.percent or "0%")

		if type(d.top_domains) == "table" then
			for _, item in ipairs(d.top_domains) do
				if type(item) == "table" and item.address then
					local dom = tostring(item.address)
					if not seen[dom] then
						seen[dom] = true
						blocked_domains[#blocked_domains + 1] = {
							domain = dom,
							count  = tonumber(item.count) or 1,
							client = ""
						}
					end
				end
			end
		end

		if #blocked_domains == 0 and type(d.requests) == "table" then
			for _, req in ipairs(d.requests) do
				if type(req) == "table" and req.rc == "NX" and req.domain then
					local dom = tostring(req.domain)
					if not seen[dom] then
						seen[dom] = true
						blocked_domains[#blocked_domains + 1] = {
							domain = dom,
							count  = 1,
							client = tostring(req.client or "")
						}
						if #blocked_domains >= 40 then break end
					end
				end
			end
		end
	end

	http.prepare_content("application/json")
	http.write(json.stringify({
		ok = true,
		total = total,
		blocked = blocked,
		percent = percent,
		domains = blocked_domains
	}))
end
