enum Vendor { auto, huawei, zte, tplink, tenda }

class VendorInfo {
  final Vendor id;
  final String name;
  final String user;
  final String pass;
  final String sep; // MAC separator the router expects
  final List<String> devicePages; // pages that usually list connected devices
  final List<String> filterPages; // pages that usually hold the MAC filter

  const VendorInfo(this.id, this.name, this.user, this.pass, this.sep,
      this.devicePages, this.filterPages);
}

/// Known page paths. Firmware differs, so these are tried one by one; if none
/// works, the user opens the page in the Router tab and uses "Scan page" /
/// "Use current page".
const vendors = <Vendor, VendorInfo>{
  Vendor.auto: VendorInfo(Vendor.auto, 'Auto detect', 'admin', '', ':', [], []),
  Vendor.huawei: VendorInfo(Vendor.huawei, 'Huawei ONT', 'telecomadmin',
      'admintelecom', ':', [
    '/html/bbsp/common/GetLanUserDevInfo.asp',
    '/html/bbsp/common/getlanuserdevinfo.asp',
    '/html/bbsp/userdevinfo/userdevinfo.asp',
    '/html/bbsp/common/lanuserinfo.asp',
    '/html/bbsp/dhcpinfo/dhcpinfo.asp',
    '/html/amp/wlaninfo/wlaninfo.asp',
    '/html/amp/wlaninfo/getassociateddeviceinfo.asp',
    '/html/amp/wlaninfo/wlanstationinfo.asp',
    '/html/bbsp/arp/arp.asp',
  ], [
    '/html/bbsp/macfilter/macfilter.asp',
    '/html/bbsp/wlanmacfilter/wlanmacfilter.asp',
  ]),
  Vendor.zte: VendorInfo(Vendor.zte, 'ZTE ONT', 'admin', 'admin', ':', [
    '/getpage.gch?pid=1002&nextpage=net_dhcp_dynamic_t.gch',
    '/getpage.gch?pid=1002&nextpage=status_lan_info_t.gch',
    '/getpage.gch?pid=1002&nextpage=net_wlanm_assoc1_t.gch',
  ], [
    '/getpage.gch?pid=1002&nextpage=sec_macfilter_t.gch',
    '/getpage.gch?pid=1002&nextpage=net_wlanm_macfilter_t.gch',
  ]),
  Vendor.tplink: VendorInfo(Vendor.tplink, 'TP-Link', 'admin', 'admin', '-', [
    '/userRpm/AssignedIpAddrListRpm.htm',
    '/userRpm/WlanStationRpm.htm',
  ], [
    '/userRpm/WlanMacFilterRpm.htm',
  ]),
  Vendor.tenda: VendorInfo(Vendor.tenda, 'Tenda', 'admin', 'admin', ':', [
    '/index.html#/online-list',
    '/advance.html',
  ], [
    '/advance.html#mac_filter',
    '/mac_filter.html',
  ]),
};

Vendor detectFromText(String raw) {
  final t = raw.toLowerCase();
  if (t.contains('huawei') || t.contains('echolife') || t.contains('hg8245') ||
      t.contains('txt_username')) return Vendor.huawei;
  if (t.contains('zte') || t.contains('zxhn') || t.contains('frm_username') ||
      t.contains('f660') || t.contains('f670')) return Vendor.zte;
  if (t.contains('tp-link') || t.contains('tplink') || t.contains('tl-wr') ||
      t.contains('archer') || t.contains('pc-login-password')) return Vendor.tplink;
  if (t.contains('tenda')) return Vendor.tenda;
  return Vendor.auto;
}

/// Normalise any MAC text to AA:BB:CC:DD:EE:FF, or null if invalid.
String? normMac(String s) {
  final hex = s.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
  if (hex.length != 12) return null;
  final up = hex.toUpperCase();
  return List.generate(6, (i) => up.substring(i * 2, i * 2 + 2)).join(':');
}
