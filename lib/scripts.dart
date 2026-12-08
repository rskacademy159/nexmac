import 'dart:convert';

/// JavaScript injected into the router's own web page. It works through all
/// same-origin frames (Huawei/ZTE use frames) and reports back over the
/// `NexMAC` JavaScript channel.
const String _helpers = r'''
function docs(){var out=[];function walk(w){try{var d=w.document;if(d){out.push(d);}for(var i=0;i<w.frames.length;i++){walk(w.frames[i]);}}catch(e){}}walk(window);return out;}
function wins(){var out=[];function walk(w){try{w.document;out.push(w);for(var i=0;i<w.frames.length;i++){walk(w.frames[i]);}}catch(e){}}walk(window);return out;}
function noDialogs(){wins().forEach(function(w){try{w.confirm=function(){return true;};w.alert=function(){};}catch(e){}});}
function vis(el){try{if(!el)return false;var r=el.getBoundingClientRect();var s=el.ownerDocument.defaultView.getComputedStyle(el);return (r.width>0||r.height>0)&&s.visibility!='hidden'&&s.display!='none';}catch(e){return false;}}
function fire(el,t){var W=el.ownerDocument.defaultView;el.dispatchEvent(new W.Event(t,{bubbles:true}));}
function setVal(el,v){try{el.focus();}catch(e){}var d=Object.getOwnPropertyDescriptor(Object.getPrototypeOf(el),'value');if(d&&d.set){d.set.call(el,v);}else{el.value=v;}['input','change','keyup','blur'].forEach(function(t){try{fire(el,t);}catch(e){}});}
function label(el,textOnly){var t=((el.innerText||'')+' '+(el.value||'')).trim();if(!textOnly){t+=' '+(el.id||'')+' '+(el.name||'')+' '+(el.getAttribute('title')||'');}return t.toLowerCase();}
function clickables(){var r=[];docs().forEach(function(d){d.querySelectorAll('button,input[type=button],input[type=submit],a,span[onclick],div[onclick],td[onclick],.btn,.button').forEach(function(e){if(vis(e))r.push(e);});});return r;}
function clickMatch(re,avoid,textOnly){var c=clickables();for(var i=0;i<c.length;i++){var t=label(c[i],textOnly);if(t.length>60)continue;if(re.test(t)&&!(avoid&&avoid.test(t))){c[i].click();return t.substring(0,40);}}return null;}
function send(o){try{NexMAC.postMessage(JSON.stringify(o));}catch(e){}}
function visiblePw(){var p=null;docs().forEach(function(d){if(p)return;var ps=d.querySelectorAll('input[type=password]');for(var i=0;i<ps.length;i++){if(vis(ps[i])){p=ps[i];break;}}});return p;}
''';

String loginJs(String user, String pass) => '''
(function(){ $_helpers
var U=${jsonEncode(user)}, P=${jsonEncode(pass)};
noDialogs();
var pw=visiblePw();
if(!pw){ send({type:'login',state:'nofield'}); return; }
var d=pw.ownerDocument, user=null;
var all=[].slice.call(d.querySelectorAll('input'));
var texts=all.filter(function(e){var t=(e.type||'text').toLowerCase();return (t=='text'||t=='email')&&vis(e);});
for(var i=0;i<texts.length;i++){ if(/user|name|account|login|admin/i.test((texts[i].id||'')+' '+(texts[i].name||'')+' '+(texts[i].placeholder||''))){user=texts[i];break;} }
if(!user){ var idx=all.indexOf(pw); for(var j=idx-1;j>=0;j--){ if(texts.indexOf(all[j])>=0){user=all[j];break;} } }
if(user && U) setVal(user,U);
setVal(pw,P);
setTimeout(function(){
  var by=clickMatch(/login|log in|sign in|signin|loginbtn|subbtn|\\u767b\\u5f55/, /logout|cancel|forgot|reset|language/, false);
  if(!by && pw.form){ try{ if(pw.form.requestSubmit) pw.form.requestSubmit(); else pw.form.submit(); by='form'; }catch(e){} }
  if(!by){ var W=pw.ownerDocument.defaultView; ['keydown','keypress','keyup'].forEach(function(t){ pw.dispatchEvent(new W.KeyboardEvent(t,{key:'Enter',keyCode:13,which:13,bubbles:true})); }); by='enter'; }
  send({type:'login',state:'submitted',by:by,userField:!!user});
},400);
})();
''';

const String checkLoginJs = '''
(function(){ $_helpers
send({type:'check', pw: !!visiblePw(), url: location.href});
})();
''';

const String _scanCore = '''
var MACRE=/([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}/g;
var IPRE=/\\b(?:\\d{1,3}\\.){3}\\d{1,3}\\b/;
var found={};
var PAGEWIFI=/wlan|wireless|wifi|wi-fi|station|assoc/i.test(location.href);
function conn(t){
  var c=''; var b='';
  if(/ssid|wlan|wi-?fi|wireless|802\\.11|2\\.4\\s*g|5\\s*g(hz)?\\b|5\\.8g|rssi|dbm/i.test(t)) c='wifi';
  else if(/ethernet|wired|\\beth\\s*\\d?\\b|\\blan\\s*\\d\\b|lan\\s*port|\\bge\\d|\\bfe\\d|\\bport\\s*\\d/i.test(t)) c='eth';
  if(c=='wifi'){ if(/5\\s*g(hz)?\\b|5\\.8g|ssid\\s*[5-8]\\b/i.test(t)) b='5G'; else if(/2\\.4|ssid\\s*[1-4]\\b/i.test(t)) b='2.4G'; }
  return {c:c,b:b};
}
function add(mac,ip,name,strong,ctx){
  mac=mac.toUpperCase().replace(/-/g,':');
  if(mac=='00:00:00:00:00:00'||mac=='FF:FF:FF:FF:FF:FF') return;
  var o=found[mac]||{mac:mac,ip:'',name:'',conn:'',band:''};
  if(ip&&(!o.ip||strong)) o.ip=ip;
  if(name&&!o.name) o.name=name;
  var k=conn(ctx||'');
  if(!k.c&&PAGEWIFI&&strong) k.c='wifi';
  if(k.c&&(!o.conn||strong)) o.conn=k.c;
  if(k.b&&!o.band) o.band=k.b;
  found[mac]=o;
}
function parseRaw(h){
  h=h.replace(/\\\\x3a/gi,':').replace(/\\\\x2e/gi,'.').replace(/\\\\x2d/gi,'-').replace(/\\\\x5f/gi,'_').replace(/\\\\x20/gi,' ');
  var re=/\\(\\s*("(?:[^"\\\\]|\\\\.)*"(?:\\s*,\\s*"(?:[^"\\\\]|\\\\.)*")+)\\s*\\)/g, m;
  while((m=re.exec(h))){
    var args=(m[1].match(/"((?:[^"\\\\]|\\\\.)*)"/g)||[]).map(function(x){return x.slice(1,-1);});
    var mac=null, ip='';
    args.forEach(function(x){ if(!mac&&/^([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\$/.test(x)) mac=x; if(!ip&&/^(\\d{1,3}\\.){3}\\d{1,3}\$/.test(x)) ip=x; });
    if(!mac) continue;
    var names=args.filter(function(x){ return x!=mac&&x!=ip&&/[a-z]/i.test(x)&&x.length>1&&x.length<40&&!/^(ipv4|ipv6|dhcp|static|online|offline|lan\\d*|ssid\\d*|eth\\d*|wifi|wlan|wired|wireless|ethernet|active|inactive|unknown|--+|null|none|pc|phone|stb|camera|other)\$/i.test(x)&&!/\\d+:\\d+/.test(x)&&!/internetgateway|landevice|wlanconfiguration/i.test(x); });
    add(mac, ip, names.length?names[names.length-1]:'', true, args.join(' '));
  }
  var mm; MACRE.lastIndex=0;
  while((mm=MACRE.exec(h))){
    var seg=h.substring(Math.max(0,mm.index-150), mm.index+150);
    var ipm=seg.match(IPRE);
    var near=h.substring(Math.max(0,mm.index-80), mm.index+120).replace(/<[^>]*>/g,' ');
    add(mm[0], ipm?ipm[0]:'', '', false, near);
  }
}
function finish(){ var list=[]; for(var k in found) list.push(found[k]); send({type:'scan', list:list, url:location.href}); }
''';

const String scanJs = '''
(function(){ $_helpers $_scanCore
docs().forEach(function(d){
  d.querySelectorAll('tr,li').forEach(function(r){
    var t=r.innerText||''; if(t.length>400) return;
    var m=t.match(MACRE); if(!m||m.length!=1) return;
    var ipm=t.match(IPRE);
    var name=t.replace(MACRE,' ').replace(IPRE,' ').split(/[\\t\\n|]+/).map(function(s){return s.trim();})
      .filter(function(s){return s.length>1&&s.length<40&&!/^[\\d\\s.:-]+\$/.test(s)&&!/online|offline|wired|wireless|ethernet|^lan|^eth|wlan|ssid|^2\\.4g|^5g|connected|dhcp|static|delete|edit|block|kbps|mbps|dbm|day|hour|min/i.test(s);})[0]||'';
    add(m[0], ipm?ipm[0]:'', name, true, t);
  });
  parseRaw(d.documentElement?d.documentElement.innerHTML:'');
});
finish();
})();
''';

/// Fetches router data pages in the background (same session cookies) and
/// pulls MACs out of their HTML/JS data, without leaving the current page.
String fetchScanJs(List<String> paths) => '''
(function(){ $_helpers $_scanCore
var P=${jsonEncode(paths)};
Promise.all(P.map(function(p){ return fetch(p,{credentials:'include'}).then(function(r){ return r.ok?r.text():''; }).catch(function(){ return ''; }); }))
.then(function(arr){
  arr.forEach(function(h,i){ PAGEWIFI=/wlan|wifi|assoc|station/i.test(P[i]); if(h&&!/txt_Password|type=.password/i.test(h)) parseRaw(h); });
  docs().forEach(function(d){ parseRaw(d.documentElement?d.documentElement.innerHTML:''); });
  finish();
});
})();
''';

/// Probe: does the current page look like a MAC filter page?
const String probeFilterJs = '''
(function(){ $_helpers
var macBox=false, txt='';
docs().forEach(function(d){
  txt+=' '+((d.body&&d.body.innerText)||'').toLowerCase();
  d.querySelectorAll('input').forEach(function(e){ var k=((e.id||'')+' '+(e.name||'')+' '+(e.placeholder||'')).toLowerCase(); if(/mac/.test(k)&&vis(e)) macBox=true; });
});
var hasFilter=/mac\\s*(address)?\\s*filter|mac\\s*access|white\\s*list|whitelist|filter mode|allow list/.test(txt);
send({type:'probe', ok: macBox||hasFilter, macBox: macBox, url: location.href, notFound: /404|not found|error/.test(txt.substring(0,200)) && txt.length<400});
})();
''';

String fillJs(String mac, String name, bool first, String sep) => '''
(function(){ $_helpers
var MAC=${jsonEncode(mac)}, NAME=${jsonEncode(name)}, FIRST=$first, SEP=${jsonEncode(sep)};
var notes=[];
noDialogs();
function macInputs(){ var r=[]; docs().forEach(function(d){ d.querySelectorAll('input').forEach(function(e){ var t=(e.type||'text').toLowerCase(); if((t=='text'||t=='')&&vis(e)&&e.maxLength!=2){ var k=((e.id||'')+' '+(e.name||'')+' '+(e.placeholder||'')+' '+(typeof e.className=='string'?e.className:'')).toLowerCase(); if(/mac/.test(k)&&!e.value) r.push(e); } }); }); return r; }
function splitInputs(){ var res=null; docs().forEach(function(d){ if(res) return; var ins=[].slice.call(d.querySelectorAll('input')).filter(function(e){return vis(e)&&e.maxLength==2;}); if(ins.length>=6) res=ins.slice(0,6); }); return res; }
function setMode(){
  docs().forEach(function(d){
    d.querySelectorAll('select').forEach(function(s){ if(!vis(s)) return;
      for(var i=0;i<s.options.length;i++){ var o=(s.options[i].text+' '+s.options[i].value).toLowerCase();
        if(/white|allow|permit|accept|\\u767d\\u540d\\u5355|\\u5141\\u8bb8/.test(o)&&!/disallow|deny|block/.test(o)){
          if(s.selectedIndex!=i){ s.selectedIndex=i; try{fire(s,'change');}catch(e){} try{ if(s.onchange) s.onchange(); }catch(e){} }
          notes.push('Mode set: '+s.options[i].text.trim()); return; } } });
    d.querySelectorAll('input[type=radio]').forEach(function(r){ var lab='';
      if(r.id){ var l=d.querySelector('label[for="'+r.id+'"]'); if(l) lab=l.innerText; }
      if(!lab&&r.parentElement) lab=r.parentElement.innerText||'';
      var k=(lab+' '+r.value+' '+r.id).toLowerCase();
      if(/white|allow|permit/.test(k)&&!/disallow|deny|block/.test(k)&&!r.checked){ r.click(); notes.push('Mode set: '+lab.trim().substring(0,30)); } });
    d.querySelectorAll('input[type=checkbox]').forEach(function(c){ var k=((c.id||'')+' '+(c.name||'')).toLowerCase();
      if(/enable|enbl/.test(k)&&/mac|filter|acl/.test(k)&&!c.checked&&vis(c)){ c.click(); notes.push('Filter enabled'); } });
  });
}
function fill(){
  var p=MAC.split(':'); var mi=macInputs(); var sp=splitInputs();
  if(mi.length){ var s=SEP; var ph=mi[0].placeholder||''; if(/-/.test(ph)) s='-'; else if(/:/.test(ph)) s=':'; setVal(mi[0], p.join(s)); notes.push('MAC typed'); }
  else if(sp){ for(var i=0;i<6;i++) setVal(sp[i],p[i]); notes.push('MAC typed (6 boxes)'); }
  else return false;
  docs().forEach(function(d){ d.querySelectorAll('input').forEach(function(e){ var k=((e.id||'')+' '+(e.name||'')).toLowerCase(); if(vis(e)&&/desc|comment|remark|devname|hostname|alias/.test(k)&&!e.value) setVal(e,NAME||'NexMAC'); }); });
  return true;
}
function save(){
  noDialogs();
  var a=clickMatch(/^\\s*\\+?\\s*add\\s*\$|^\\s*\\u6dfb\\u52a0\\s*\$/, null, true);
  if(a) notes.push('Clicked: '+a);
  setTimeout(function(){
    noDialogs();
    var c=clickMatch(/apply|save|submit|confirm|^\\s*ok\\s*\$|\\u4fdd\\u5b58|\\u5e94\\u7528/, /cancel|delete|remove|refresh|reset|logout|restore/, true)
       || clickMatch(/apply|save|submit/, /cancel|delete|remove|refresh|reset|logout|restore/, false);
    notes.push(c?('Clicked: '+c):'No Apply/Save button found');
    send({type:'fill', ok: !!(a||c), notes: notes});
  }, a?900:300);
}
if(FIRST) setMode();
if(fill()){ setTimeout(save, 500); }
else {
  var n=clickMatch(/^\\s*\\+?\\s*(new|add|add new)\\s*\$|\\u65b0\\u5efa|\\u6dfb\\u52a0/, /delete|remove|cancel/, true)
     || clickMatch(/btnadd|btn_add|addbtn|newbtn|btnnew/, /delete|remove/, false);
  if(n){ notes.push('Clicked: '+n);
    setTimeout(function(){ if(FIRST) setMode(); if(fill()) setTimeout(save,500); else send({type:'fill',ok:false,notes:notes.concat(['No MAC box after Add'])}); },1500);
  } else send({type:'fill',ok:false,notes:notes.concat(['No MAC box or Add button on this page'])});
}
})();
''';
