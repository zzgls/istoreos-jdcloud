local m, s, o

m = Map("network", translate("上网向导"),
	translate("选择 WAN 上网方式并填写参数，然后点“保存并应用”。WiFi 名称和密码在“WiFi 快速设置”里改。"))

s = m:section(NamedSection, "wan", "interface", translate("WAN 上网方式"))
s.addremove = false

o = s:option(ListValue, "proto", translate("上网方式"))
o:value("dhcp", translate("自动获取 (DHCP) — 光猫/上级路由直接插 WAN 口"))
o:value("pppoe", translate("宽带拨号 (PPPoE) — 需要账号密码"))
o:value("static", translate("静态 IP — 手动填地址"))
o.default = "dhcp"
o.rmempty = false

o = s:option(Value, "username", translate("PPPoE 用户名"))
o:depends("proto", "pppoe")

o = s:option(Value, "password", translate("PPPoE 密码"))
o.password = true
o:depends("proto", "pppoe")

o = s:option(Value, "ipaddr", translate("IP 地址"))
o:depends("proto", "static")

o = s:option(Value, "netmask", translate("子网掩码"))
o:depends("proto", "static")

o = s:option(Value, "gateway", translate("网关"))
o:depends("proto", "static")

o = s:option(Value, "dns", translate("DNS 服务器"))
o:depends("proto", "static")
o.description = translate("多个用空格分隔，例如 223.5.5.5 119.29.29.29")

return m
