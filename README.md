# JDCloud RE-CP-02锛堥瞾鐝矾鐢卞櫒锛塐penWrt 瀹氬埗鍥轰欢

鍩轰簬 **瀹樻柟 OpenWrt 25.12.5**锛坮amips/mt7621锛変负 **浜笢浜?RE-CP-02锛堥瞾鐝級** 鎵撻€犵殑瀹氬埗鍥轰欢銆?璁捐鍘熷垯锛?*鍩虹鍔熻兘鍏ㄩ儴鐑у叆鍥轰欢闀滃儚锛堝嚭鍘傚嵆鏈夈€佹棤闇€鑱旂綉锛夛紱iStore 鐩稿叧鎵╁睍浠呭湪鑱旂綉鍚庤嚜鍔ㄤ笅杞藉埌 TF 鍗?*銆?
---

## 涓€銆佸浐浠跺唴缃姛鑳斤紙鐑у叆 flash / squashfs锛屽紑绠卞嵆鐢級

| 鍔熻兘 | 璇存槑 |
|---|---|
| 鎸囩ず鐏姸鎬佹満 | `/usr/sbin/ledstate.sh`锛岀孩/钃?缁夸笁鑹茶瘖鏂紱鎸?*榛樿璺敱**鍒ゆ柇涓婅锛堟湁绾?wan 涓?wwan WiFi STA 閮介€傜敤锛?|
| WiFi 鐑偣 | `TianYiWiFi`锛?.4G + 5G 鍙岄锛?*寮€鏀炬棤瀵嗙爜** |
| 鏃犵嚎 Mesh 缁勭綉 | `TianYiMesh`锛?02.11s / SAE锛夛紝鍚屽浐浠惰澶囪嚜鍔ㄤ簰杩烇紱鏀寔鏈夌嚎鍥炵▼ |
| 涓婃父 WiFi锛圫TA锛墊 **涓嶉缃?*锛氳嚜琛屽湪銆岀綉缁?鈫?鏃犵嚎銆嶆壂鎻忓苟鍔犲叆浣犵殑 WiFi锛堣涓嬫枃锛?|
| 鑷姩鎸傝浇纭洏 | 寮€鏈鸿嚜鍔ㄦ妸 TF/eMMC 鐨?ext4 鍒嗗尯鎸備负 `/overlay`锛坋xtroot锛夛紝**涓嶄緷璧栫綉缁?* |
| 闃茬伀澧?| wan zone 宸查鐣?`wwan` 缃戠粶鍚嶏紝閰嶅ソ STA 鍚庡彲鐩存帴 NAT 涓婄綉 |

> 浠ヤ笂鍏ㄩ儴鍦ㄥ浐浠堕暅鍍忛噷锛?*棣栨鍚姩鍗崇敓鏁?*锛屾柇缃戜篃鑳界敤銆?
### 閰嶇疆涓婃父 WiFi锛堣仈缃戜笂缃戝彛锛?
鍥轰欢**涓嶉缃?*浠讳綍涓婃父 WiFi 鐨?SSID/瀵嗙爜銆傚埛瀹屽悗璇疯嚜琛岄厤缃細

- **Web**锛氱綉缁?鈫?鏃犵嚎 鈫?鍦?2.4G锛坮adio0锛夌偣銆屾壂鎻忋€嶁啋 閫変綘鐨?WiFi 杈撳叆瀵嗙爜 鈫?  銆岀綉缁溿€嶉€?`wan`锛堟垨鏂板缓缃戠粶濡?`wwan`锛屽苟纭瀹冨湪 wan 闃茬伀澧欏尯锛夆啋 淇濆瓨骞跺簲鐢ㄣ€?- **鍛戒护琛?*锛?
```sh
uci set wireless.wwan=wifi-iface
uci set wireless.wwan.device='radio0'
uci set wireless.wwan.network='wwan'
uci set wireless.wwan.mode='sta'
uci set wireless.wwan.ssid='浣犵殑WiFi'
uci set wireless.wwan.encryption='psk2'
uci set wireless.wwan.key='浣犵殑瀵嗙爜'
uci commit wireless
uci set network.wwan=interface
uci set network.wwan.proto='dhcp'
uci commit network
wifi reload
```

`wwan` 宸插湪闃茬伀澧?wan 鍖洪噷锛岄厤濂藉悗鍙洿鎺ヤ笂缃戙€傛湁绾?WAN 鍒欐妸缃戠嚎鎻掑埌 wan 鍙ｅ嵆鍙紙`wan` 鎺ュ彛榛樿 DHCP锛夈€?
## 浜屻€佽仈缃戝悗鑷姩涓嬭浇鍒?TF 鍗★紙/overlay锛夌殑鍐呭

鍥轰欢妫€娴嬪埌缃戠粶姝ｅ父鍚庯紝鐢?`/usr/sbin/autoprov.sh` 鑷姩涓嬭浇骞跺畨瑁呭埌 TF 鍗?overlay锛?
- **iStore 搴旂敤鍟嗗簵**锛坙uci-app-store锛?- **argon 涓婚**
- **quickstart / istorex**锛堥椤靛悜瀵笺€佺綉缁滃悜瀵硷級
- 鏈嶅姟/瀛樺偍锛歴amba4銆乼tyd銆乨dns銆乽pnp銆亀ol銆乭d-idle銆乨iskman銆乧ifs锛?*nfs 宸茬Щ闄?*锛氫笂娓?kernel bug #25747锛屽姞杞?sunrpc 浼氬穿锛?- **oaf / appfilter**锛堝簲鐢ㄨ繃婊わ級
- unishare锛堟枃浠跺叡浜紝鑷甫 Samba + WebDAV锛夈€乴uci-fan
- **docker 鍏ㄥ妗?*锛歞ockerd / containerd / runc / tini / docker CLI + dockergo 绠＄悊鐣岄潰

杩欎簺**涓嶇儳鍏ュ浐浠?*锛屽彧鍦ㄨ仈缃戝悗涓嬭浇锛屼繚鎸佸浐浠剁簿绠€銆乀F 鍗″彲鎷旀彃閲嶇疆銆?
## 涓夈€佷笅杞藉唴瀹硅鏄?
| 鏂囦欢 | 鐢ㄩ€?|
|---|---|
| `openwrt-25.12.5-ramips-mt7621-jdcloud_re-cp-02-squashfs-sysupgrade.bin` | 鍥轰欢鏈綋锛圤penWrt 鐢ㄦ埛鐢?sysupgrade 鍒峰叆锛?|
| `istore-extras.tar.gz` | iStore 鎵╁睍鏁村悎鍖咃紙鍥轰欢鑱旂綉鍚庤嚜鍔ㄤ笅杞斤級 |
| `istore-extras.tar.gz.001` / `.002` | 鍚屼笂鐨勫垎鐗囷紙Gitee 鍗曟枃浠?100MB 闄愬埗锛屼笅杞藉悗 `cat` 鍚堝苟锛?|

- **GitHub**锛歚istore-extras.tar.gz` 涓哄崟涓€瀹屾暣鏂囦欢銆?- **Gitee**锛氬洜鍗曢檮浠?100MB 涓婇檺锛屾媶涓?`.001` + `.002` 涓ょ墖锛涘浐浠惰剼鏈細鑷姩涓嬭浇骞跺悎骞舵牎楠屻€?- **bootloader锛坲-boot锛?*锛歊E-CP-02 鐨?u-boot 涓哄嚭鍘傛棦鏈夛紝**姝ｅ父鍗囩骇鏃犻渶鏀瑰姩**锛涙湰鍖呮彁渚涚殑鏄?OpenWrt 绯荤粺闀滃儚銆?
### 鏍￠獙鍊硷紙SHA256锛?
```
鍥轰欢 sysupgrade.bin : e16ef6b267b2d8a44f14dab5a7f9612571d63803139bc6e271025a268025bce3
istore-extras.tar.gz: 741651f838567d2d039af3fda6eaa6e93b85c407ed9bacf0097ec100b8b5ce1f
```

> **鍥藉唴缃戠粶浼樺寲**锛氬浐浠跺唴 `autoprov` 浼氳嚜鍔ㄦ妸瀹樻柟 apk 婧?`downloads.openwrt.org` 鍒囨崲鍒版竻鍗?TUNA 闀滃儚
> 锛堜粎鎹㈠煙鍚嶃€佷繚鐣欏師璺緞锛夛紝鍚﹀垯鍥藉唴鎷夊畼鏂规簮鏋佹參銆傛捣澶栫敤鎴峰闇€鏀瑰洖锛岀紪杈?> `/etc/apk/repositories.d/distfeeds.list` 鎴栧幓鎺?`autoprov.sh` 閲岀殑 `use_fast_apk_mirror` 鍗冲彲銆?
## 鍥涖€佸埛鏈烘柟娉?
### A. 褰撳墠宸叉槸 OpenWrt / iStoreOS锛堟帹鑽愶級

```sh
# 鎶婂浐浠朵紶鍒拌矾鐢卞櫒 /tmp 鍚庯細
sha256sum /tmp/openwrt-*.bin        # 鏍稿鏍￠獙鍊?sysupgrade -n /tmp/openwrt-*.bin    # -n 涓嶄繚鐣欓厤缃紝鍏ㄦ柊棣栧惎
```

鎴?Web 鐣岄潰锛氱郴缁?鈫?澶囦唤/鍗囩骇 鈫?鍒峰啓鍥轰欢锛堜笉淇濈暀閰嶇疆锛夈€?
### B. 鍘熷巶鍥轰欢 鈫?OpenWrt

RE-CP-02 鍘熷巶杞?OpenWrt 閫氬父闇€鍊熷姪 u-boot/tftp 鎭㈠妯″紡鎴栦覆鍙ｏ紝鍏蜂綋瑙嗗師鍘傜増鏈€屽畾銆傚埛鍏?OpenWrt 鍚庯紝鍚庣画鍗囩骇鐢ㄤ笂闈㈢殑 sysupgrade 鍗冲彲銆?
### 棣栧惎琛屼负

1. 棣栨鍚姩鑷姩搴旂敤鍐呯疆缃戠粶/鏃犵嚎/闃茬伀澧欓厤缃紱
2. 妫€娴嬪埌 TF/eMMC 纭洏鍚庤嚜鍔ㄦ寕杞戒负 `/overlay` 骞堕噸鍚竴娆★紱
3. 鑱旂綉鍚庤嚜鍔ㄤ笅杞?iStore 鎵╁睍鍖呭埌 TF 鍗″苟瀹夎銆?
## 鐗堟湰鏇存柊锛堣繎鏈燂級

- **v3.26**锛氳ˉ瑁?`kmod-veth`锛圖ocker bridge 缃戠粶蹇呴渶锛涗箣鍓?`docker run` 鎶?veth pair `operation not supported`锛岃鍚?bridge 姝ｅ父锛夛紱宕╂簝鍥炴粴鍚庤嚜鍔ㄦ竻鐞?0 瀛楄妭鐨?modules.d 娈嬬暀骞堕噸杞?batman-adv锛堜箣鍓嶄細涓柇 kmodloader 瀵艰嚧 bat0/mesh 涓嶅姞杞斤級銆?- **v3.25**锛?*淇 provisioning 闃舵鍋跺彂鏁存満鍗℃**銆傛牴鍥犳槸 OpenWrt 涓婃父 bug [openwrt/openwrt#25747](https://github.com/openwrt/openwrt/issues/25747)锛坮amips/mt7621 MIPS 妯″潡鍔犺浇鍣?PLT 瓒呭嚭 256MiB 璺宠浆绐楀彛锛夆啋 鍔犺浇 sunrpc.ko 鏃跺唴鏍?paging fault 鈫?RCU stall銆倃orkaround锛氫笉鍐嶅畨瑁?NFS 鏈嶅姟绔紙nfs-kernel-server/nfs-utils锛夛紝骞舵妸 nfs 鐨?modules.d 鏉＄洰绉诲埌 `/etc/modules.d-off/`锛屼笉鍐嶈嚜鍔ㄥ姞杞?sunrpc銆?- **v3.24**锛氶拡瀵归娆?provision 閲嶈礋杞介樁娈靛伓鍙戞寕姝?閲嶅惎鐨勫姞鍥猴細寮€鏈鸿嚜鍔ㄥ湪 extroot 寤?512M swap锛涙娴嬩笉鍒版棤绾挎帴鍙ｆ椂鎸変緷璧栭『搴?insmod 鑷姩鎭㈠ WiFi锛泂yslog 钀藉埌 `/overlay/log/messages` 渚夸簬涓嬫鐣欒瘉鎹€?- **v3.23**锛氱Щ闄ゅ浐浠堕噷鍐欐鐨勪笂娓?WiFi锛坄ziroom501` 鍙婂叾瀵嗙爜锛夆€斺€?鏃犵嚎妯℃澘涓嶅啀棰勭疆 wwan STA iface锛岀綉缁滄ā鏉夸笉鍐嶉缃?wwan 鎺ュ彛锛涗笂娓?WiFi 鏀圭敱鐢ㄦ埛鑷鍦ㄣ€岀綉缁?鈫?鏃犵嚎銆嶆壂鎻忓姞鍏ワ紙瑙佷笂鏂囥€岄厤缃笂娓?WiFi銆嶏級銆?- **v3.22**锛氫慨澶?quickstart 棣栭〉涓€鐩磋浆鍦堜笉鏄剧ず鏁版嵁 鈥斺€?`istore_backend.lua` 杩樿繛鏃х殑 TCP 3038锛岃€?quickstart 0.18 鐨?HTTP API 鍦?unix socket `/var/run/quickstart/http.sock`锛堝凡鏀逛负杩?socket锛夛紱琛ヨ `bash`锛堣澶囧垪琛?纾佺洏鐘舵€侀渶瑕侊級鍜?`ip-tiny`锛堢鍙ｅ垪琛ㄩ渶瑕?`ip -json`锛屽苟淇 `/sbin/ip` 閾炬帴锛夈€?
- **v3.21**锛氫慨澶嶆墿灞曞寘瑙ｅ寘鍚庢枃浠舵潈闄愶紙tar 鍐呮枃浠朵负 0666锛屼簩杩涘埗 / init 鑴氭湰缂烘墽琛屼綅锛夊鑷?**quickstart 棣栭〉璺宠浆鍒般€岀姸鎬併€?*銆乨dnsto / webdav2 / unishare / nfs / cifs / mergerfs / luci-fan 绛夋棤娉曞惎鐢ㄧ殑闂锛涗笉鍐嶅惎鐢ㄧ嫭绔嬬殑 webdav2锛堜笌 unishare 鑷甫鐨?WebDAV 绔彛鍐茬獊锛夛紱**鎸囩ず鐏敼涓烘寜榛樿璺敱鍒ゆ柇**锛寃wan 涓婄綉鏃舵樉绀虹豢鐏€?- **v3.19**锛歞ockerd 鐨?init 鑴氭湰琛ユ墽琛屼綅锛宒ocker 鑷姩鍚姩銆?- **v3.18**锛氭墿灞曞寘浼樺厛 GitHub锛?0 绉掑唴鏈笅瀹岃嚜鍔ㄥ洖閫€ Gitee 鍒嗙墖銆?
## 浜斻€佽嚜琛岀紪璇?
鏈」鐩敤瀹樻柟 **ImageBuilder + `FILES=v3/files` 鍙犲姞** 鏋勫缓锛堜笉鏀?OpenWrt 婧愮爜锛夛細

```sh
make image PROFILE=jdcloud_re-cp-02 PACKAGES="..." FILES="$PWD/v3/files"
```

GitHub Actions 宸ヤ綔娴?`.github/workflows/build-openwrt-v3.yml` 涓€閿瀯寤恒€?
## 鍏€佺洰褰曠粨鏋?
```
v3/
鈹溾攢鈹€ files/              # 鍙犲姞杩涘浐浠舵牴鏂囦欢绯荤粺鐨勮嚜瀹氫箟鏂囦欢
鈹?  鈹溾攢鈹€ etc/jdcloud-v3/     # network / wireless 閰嶇疆妯℃澘
鈹?  鈹溾攢鈹€ etc/uci-defaults/   # 棣栧惎鑴氭湰
鈹?  鈹溾攢鈹€ etc/rc.local        # 寮€鏈鸿嚜鍚?鈹?  鈹斺攢鈹€ usr/sbin/           # ledstate/meshrole/netdiag/autoprov 鑴氭湰
鈹斺攢鈹€ extras/             # iStore 鎵╁睍婧?tar 鍖咃紙宸叉暣鍚堜负鍗曚竴鍙戝竷鍖咃級
```

---

*鍥轰欢鏈綋 = 瀹樻柟 OpenWrt 25.12.5锛涙湰椤圭洰鍐呭鍧囦负鍙犲姞鏂囦欢涓庤剼鏈紝涓嶄慨鏀?OpenWrt 婧愮爜銆?