.pragma library

function connected(link) {
    return !!link && ['connected','online','ready'].indexOf(link.state) >= 0;
}

// Linux lists one entry per route. Prefer the lowest-metric usable default.
function defaultInterface(table, ipv6) {
    var best = Infinity, name = '';
    String(table || '').trim().split(/\n/).forEach(function (line) {
        var f = line.trim().split(/\s+/);
        if (ipv6 ? f.length < 10 || !/^0{32}$/.test(f[0]) || f[1] !== '00' :
                   f.length < 8 || f[1] !== '00000000' || f[7] !== '00000000') return;
        var flags = parseInt(f[ipv6 ? 8 : 3], 16);
        var metric = parseInt(f[ipv6 ? 5 : 6], ipv6 ? 16 : 10);
        if ((flags & 1) && !(flags & 0x200) && metric < best) {
            best = metric;
            name = f[ipv6 ? 9 : 0];
        }
    });
    return name;
}

function status(result, info, routes) {
    if (!result || !result.returnValue) return { known:false };
    var types = ['wired','wifi'].filter(function (k) { return connected(result[k]); });
    var active = '';
    var route = routes && (defaultInterface(routes.ipv4) || defaultInterface(routes.ipv6, true));
    if (route) {
        active = types.filter(function (k) { return result[k].interfaceName === route; })[0] || '';
    } else if (types.length === 1) active = types[0];
    else active = types.filter(function (k) { return result[k].isDefault === true; })[0] || '';
    var link = result[active] || {}, v6 = link.ipv6 || {};
    var dns = [link.dns1,link.dns2,link.dns3,v6.dns1,v6.dns2,v6.dns3].filter(function (v,i,a) {
        return v && a.indexOf(v) === i;
    });
    return { known:true, wifi:connected(result.wifi), ssid:(result.wifi || {}).ssid || '',
             wired:connected(result.wired), active:active, ip:link.ipAddress || v6.ipAddress || '',
             mask:link.netmask || '', gateway:link.gateway || v6.gateway || '', dns:dns.join(', '),
             mac:link.macAddress || ((info || {})[active+'Info'] || {}).macAddress || '' };
}
