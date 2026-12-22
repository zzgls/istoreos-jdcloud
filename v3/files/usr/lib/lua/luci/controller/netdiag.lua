module("luci.controller.netdiag", package.seeall)

function index()
	entry({"admin", "status", "netdiag"}, template("netdiag"), "网络诊断", 90).dependent = false
end