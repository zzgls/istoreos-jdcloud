local m = Map("wireless", translate("WiFi 快速设置"),
	translate("修改 2.4G / 5G 的 WiFi 名称和密码。两台同固件设备请保持相同设置（自动组网/漫游用同一 SSID）。"))

local function add_iface(sid, title)
	local s = m:section(NamedSection, sid, "wifi-iface", title)
	s.addremove = false

	local o = s:option(Value, "ssid", translate("WiFi 名称 (SSID)"))
	o.rmempty = false
	o.default = "TianYiWiFi"

	o = s:option(ListValue, "encryption", translate("加密方式"))
	o:value("none", translate("无密码 / 开放"))
	o:value("psk2", translate("WPA2-PSK"))
	o:value("sae", translate("WPA3-SAE"))
	o.default = "none"

	o = s:option(Value, "key", translate("WiFi 密码"))
	o.password = true
	o.rmempty = true
	o.description = translate("开放网络不用填；加密至少 8 位。")

	return s
end

add_iface("default_radio0", "2.4G WiFi")
add_iface("default_radio1", "5G WiFi")

-- 802.11r: 只有加密(psk2/sae)时才开, 开放网不设(hostapd 的 FT 不支持开放)
m.on_after_commit = function(self)
	local w = require("luci.model.uci").cursor()
	for _, sid in ipairs({"default_radio0", "default_radio1"}) do
		local enc = w:get("wireless", sid, "encryption")
		if enc == "psk2" or enc == "sae" or enc == "psk-mixed" then
			w:set("wireless", sid, "ieee80211r", "1")
			w:set("wireless", sid, "mobility_domain", "4a6a")
			w:set("wireless", sid, "ft_over_ds", "1")
			w:set("wireless", sid, "ft_psk_generate_local", "1")
		else
			w:delete("wireless", sid, "ieee80211r")
		end
	end
	w:commit("wireless")
end

return m
