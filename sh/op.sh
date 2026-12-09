#!/bin/bash
set -x

# ============================================================
# 1. 添加 istore 软件源（必须在 feeds update 之前）
# ============================================================
grep -q "src-git istore" feeds.conf.default || \
echo 'src-git istore https://github.com/linkease/istore;main' >> feeds.conf.default

# ============================================================
# 2. 克隆第三方插件（在 feeds update/install 之前）
# ============================================================

# --- luci-theme-maofan (guangyin53222 修改版，含 app/data/stun) ---
git clone --depth 1 https://github.com/guangyin53222/luci-theme-maofan op-maofan
# 清理无关文件
rm -rf op-maofan/{.git,.github,docs,scripts,tests,LICENSE,NOTICE,README.md,install.sh}
# 将 packages 下的子包提到 package/ 目录（解决嵌套层级）
mkdir -p package/maofan
mv op-maofan/packages/* package/maofan/
rm -rf op-maofan

# --- OpenAppFilter (内核模块 + 应用过滤) ---
git clone --depth=1 https://github.com/destan19/OpenAppFilter package/OpenAppFilter

# --- luci-app-harbor-file (文件管理器) ---
git clone --depth=1 https://github.com/destan19/luci-app-harbor-file package/luci-app-harbor-file

# --- luci-app-gecoosac (集客 AC 控制器) ---
git clone --depth=1 https://github.com/laipeng668/luci-app-gecoosac package/luci-app-gecoosac

# --- luci-app-tcpdump (tcpdump Web 界面，Lua 版) ---
git clone --depth=1 https://github.com/KFERMercer/luci-app-tcpdump.git package/luci-app-tcpdump
# --- luci-app-zwrt-turboacc (turboacc 加速插件) ---
git clone --depth=1 https://github.com/guangyin53222/luci-app-zwrt-turboacc package/luci-app-zwrt-turboacc
# ============================================================
# 3. kernel vermagic 固定
# ============================================================
sed -ie 's/^\(.\).*vermagic$/\1cp $(TOPDIR)\/.vermagic $(LINUX_DIR)\/.vermagic/' include/kernel-defaults.mk
grep HASH target/linux/generic/kernel-6.12 | awk -F'HASH-' '{print $2}' | awk '{print $1}' | md5sum | awk '{print $1}' > .vermagic

# ============================================================
# 4. 克隆 xd / porxy feeds
# ============================================================
git clone -b packages --depth 1 --single-branch https://github.com/guangyin53222/openwrt-feeds package/xd
git clone -b porxy --depth 1 --single-branch https://github.com/guangyin53222/openwrt-feeds package/porxy

# ============================================================
# 5. 删除不需要的包
# ============================================================
rm -rf feeds/luci/applications/{luci-app-dockerman,luci-app-samba4,luci-app-aria2,luci-app-diskman}
rm -rf feeds/packages/net/{samba4,v2ray-geodata,mosdns,sing-box,aria2,ariang,adguardhome}

# ============================================================
# 6. uhttpd → luci-nginx 替换
# ============================================================
sed -i '/luci-app-attendedsysupgrade/d' \
    feeds/luci/collections/luci-nginx/Makefile \
    feeds/luci/collections/luci-ssl-openssl/Makefile \
    feeds/luci/collections/luci-ssl/Makefile \
    feeds/luci/collections/luci/Makefile

sed -i 's/+uhttpd /+luci-nginx /g' feeds/luci/collections/luci/Makefile
sed -i 's/+uhttpd-mod-ubus //' feeds/luci/collections/luci/Makefile
sed -i 's/+uhttpd /+luci-nginx /g' feeds/luci/collections/luci-light/Makefile
sed -i "s/+luci /+luci-nginx /g" feeds/luci/collections/luci-ssl-openssl/Makefile
sed -i "s/+luci /+luci-nginx /g" feeds/luci/collections/luci-ssl/Makefile
sed -i 's/+uhttpd +uhttpd-mod-ubus /+luci-nginx /g' feeds/packages/net/wg-installer/Makefile
sed -i '/uhttpd-mod-ubus/d' feeds/luci/collections/luci-light/Makefile
sed -i 's/+luci-nginx \\$/+luci-nginx/' feeds/luci/collections/luci-light/Makefile

# ============================================================
# 7. 打 patch
# ============================================================
pushd feeds/luci || exit 1
for patch in *.patch; do
    [ -f "$patch" ] || continue
    echo "Applying $patch ..."
    patch -p1 --no-backup-if-mismatch < "$patch" || {
        echo "ERROR: Failed to apply $patch"
        popd
        exit 1
    }
done
popd

for patch in *.patch; do
    [ -f "$patch" ] || continue
    echo "Applying $patch ..."
    patch -p1 --no-backup-if-mismatch < "$patch" || {
        echo "ERROR: Failed to apply $patch"
        exit 1
    }
done

# ============================================================
# 8. 替换核心组件（fstools / util-linux / nghttp3 / ngtcp2 / curl / nginx / golang）
# ============================================================
# fstools
rm -rf package/system/fstools
git clone https://github.com/sbwml/package_system_fstools -b openwrt-25.12 package/system/fstools

# util-linux
rm -rf package/utils/util-linux
git clone https://github.com/sbwml/package_utils_util-linux -b openwrt-25.12 package/utils/util-linux

# nghttp3
rm -rf feeds/packages/libs/nghttp3
git clone https://github.com/sbwml/package_libs_nghttp3 package/libs/nghttp3

# ngtcp2
rm -rf feeds/packages/libs/ngtcp2
git clone https://github.com/sbwml/package_libs_ngtcp2 package/libs/ngtcp2

# curl
rm -rf feeds/packages/net/curl
git clone https://github.com/sbwml/feeds_packages_net_curl feeds/packages/net/curl

# nginx
rm -rf feeds/packages/net/nginx
git clone https://github.com/sbwml/feeds_packages_net_nginx feeds/packages/net/nginx -b openwrt-25.12
sed -i 's/procd_set_param stdout 1/procd_set_param stdout 0/g;s/procd_set_param stderr 1/procd_set_param stderr 0/g' feeds/packages/net/nginx/files/nginx.init

# nginx-ubus 调优
sed -i 's/ubus_parallel_req 2/ubus_parallel_req 6/g' feeds/packages/net/nginx/files-luci-support/60_nginx-luci-support
sed -i '/ubus_parallel_req/a\        ubus_script_timeout 300;' feeds/packages/net/nginx/files-luci-support/60_nginx-luci-support

# nginx-util
sed -i '/\/etc\/nginx\/uci.conf.template/d' feeds/packages/net/nginx-util/Makefile

# uwsgi 超时 & 性能
sed -i '$a cgi-timeout = 600' feeds/packages/net/uwsgi/files-luci-support/luci-*.ini
sed -i '/limit-as/c\limit-as = 5000' feeds/packages/net/uwsgi/files-luci-support/luci-webui.ini
sed -i "s/procd_set_param stderr 1/procd_set_param stderr 0/g" feeds/packages/net/uwsgi/files/uwsgi.init
sed -i 's/threads = 1/threads = 2/g' feeds/packages/net/uwsgi/files-luci-support/luci-webui.ini
sed -i 's/processes = 3/processes = 4/g' feeds/packages/net/uwsgi/files-luci-support/luci-webui.ini
sed -i 's/cheaper = 1/cheaper = 2/g' feeds/packages/net/uwsgi/files-luci-support/luci-webui.ini

# rpcd 超时
sed -i 's/option timeout 30/option timeout 60/g' package/system/rpcd/files/rpcd.config
sed -i 's#20) \* 1000#60) \* 1000#g' feeds/luci/modules/luci-base/htdocs/luci-static/resources/rpc.js

# luci-compat 描述换行清理
sed -i '/<br \/>/d' feeds/luci/modules/luci-compat/luasrc/view/cbi/full_valuefooter.htm

# golang 27.x
rm -rf feeds/packages/lang/golang
git clone https://github.com/sbwml/packages_lang_golang -b 27.x feeds/packages/lang/golang

# ============================================================
# 9. feeds 更新 & 安装
# ============================================================
./scripts/feeds update -a
./scripts/feeds install -a

# ============================================================
# 10. ttyd 免密 root 登录
# ============================================================
sed -i 's|/bin/login|/bin/login -f root|g' feeds/packages/utils/ttyd/files/ttyd.config

# ============================================================
# 11. 定制 banner & openwrt_release
# ============================================================
rm -rf package/base-files/files/etc/banner

sed -i "s/%D %V %C/%D %V $(TZ=UTC-8 date +%Y.%m.%d)/" package/base-files/files/etc/openwrt_release
sed -i "s/%R/by $OP_author/" package/base-files/files/etc/openwrt_release

date=$(date +"%Y-%m-%d")

cat > package/base-files/files/etc/banner << EOF
                                                    
  _______                     ________        __
 |       |.-----.-----.-----.|  |  |  |.----.|  |_
 |   -   ||  _  |  -__|     ||  |  |  ||   _||   _|
 |_______||   __|_____|__|__||________||__|  |____|
          |__|
 -----------------------------------------------------
         %D ${date} by $OP_author                     
 -----------------------------------------------------
EOF
