import QtQuick 2.9
import "../ui"
import "../data/Catalog.js" as Cat
import "../data/AppNameOrder.js" as AppNameOrder
import "../data/Locale.js" as Locale
import "../data/Regions.js" as Regions
import "../data/Messages.js" as Messages
import "../data/HomeAppearance.js" as HomeAppearance

QtObject {
    id: pageSource
    property var host
    property var view
    property var refreshTask
    property var clockDisplay
    property var dialog
    property MaintenanceCatalog maintenance

    function settingsAppRows(system) {
        var state = host.storeState();
        return host.candidates.filter(function (app) { return app.id !== Cat.SETTINGS_ID && !!app.systemEntry === system; }).map(function (app) {
            var name = Ui.appName(app);
            var hidden = !!Cat.isHidden(app.id, state);
            return { label: name, appArtwork: app, page: 'app:' + app.id, value: host.visibilityLabel(!hidden),
                     appHidden: hidden, sortKey: AppNameOrder.key(name) };
        }).sort(function (a, b) {
            return Number(a.appHidden) - Number(b.appHidden) || a.sortKey.localeCompare(b.sortKey) ||
                   a.label.localeCompare(b.label) || a.page.localeCompare(b.page);
        });
    }

    function networkPage() {
        var n=host.deviceStatus.network, unknown=Ui.text('Unavailable'), off=Ui.text('Not Connected');
        var rows=[
            { group:Ui.text('Connection'), label:Ui.text('Wi-Fi'), value:n.known ? (n.wifi ? n.ssid || Ui.text('Connected') : off) : unknown, readOnly:true },
            { label:Ui.text('Ethernet'), value:n.known ? (n.wired ? Ui.text('Connected') : off) : unknown, readOnly:true }
        ];
        var details=n.active ? [['IP Address',n.ip],['Subnet Mask',n.mask],['Router',n.gateway],['DNS',n.dns],
                    [n.active==='wired' ? 'Ethernet Address' : 'Wi-Fi Address',n.mac]] : [];
        details=details.filter(function(d){return !!d[1];});
        if (!details.length) details=[['Network', n.known && !n.wired && !n.wifi ? off : unknown]];
        details.forEach(function(d,i){rows.push({group:i===0 ? Ui.text('Status') : '', label:Ui.text(d[0]),
                                                  value:d[1],readOnly:true,plain:true});});
        return {title:Ui.text('Network'),rows:rows};
    }
    function saverPage(id) {
        var saver=host.screenSaver, selection=saver.selection;
        function diskSize(mb){return mb>=1000 ? (mb/1000).toFixed(1)+' GB' : mb.toFixed(1)+' MB';}
        function time(n){return n ? Ui.text('%1 Minutes',n) : Ui.text('Never');}
        if (id==='saver') return {title:Ui.text('Screen Saver'),illustration:'saver:landscape',rows:[
            {label:Ui.text('Current Selection'),value:Ui.text(selection),page:'saver:selection',
             note:Ui.text('Choose the screen saver you want to use.')},
            {label:Ui.text('Start After'),value:time(saver.minutes),choices:[2,5,10,15,30,0],
             current:saver.minutes,format:time,choose:host.setSaverMinutes},
            {label:Ui.text('Show During Music and Podcasts'),value:host.onOff(host.prefs.saverDuringAudio!==false),
             act:function(){host.setPref('saverDuringAudio',host.prefs.saverDuringAudio===false);host.refreshSettings();}},
            {group:Ui.text('Screen Saver Preferences'),label:Ui.text('Aerials'),page:'saver:aerials',
             note:Ui.text('Choose the Aerials you want to see, including landscapes from around the world.')},
            {label:Ui.text('Memories & Slideshows'),page:'saver:photos',
             note:Ui.text('Use File Sharing to add photos to the “photos” folder for slideshows.')},
            {label:Ui.text('Snoopy'),page:'saver:snoopy'}
        ]};
        if (id==='saver:selection') {
            var art = {'Shuffle':'shuffle','Aerials':'aerials','Memories & Slideshows':'photos','Snoopy':'snoopy'};
            return {title:Ui.text('Current Selection'),rows:Object.keys(art).map(function(name){
                return {label:Ui.text(name),illustration:'saver:'+art[name], checked:selection===name,
                        pick:function(){host.setPref('saverSelection',name);}};
            })};
        }
        var packs = saver.snoopyPackages;
        var source = saver.snoopy;
        function info(key) {
            return source ? source.packageInfo(key) : {ready:false,busy:false,deleting:false,usedMB:0,sizeMB:0};
        }
        if (id==='saver:snoopy') {
            var sound=saver.snoopySound;
            return {title:Ui.text('Snoopy'),illustration:'saver:snoopy',rows:[
                {label:Ui.text('Preview'),act:function(){host.tryScreenSaver('Snoopy');}},
                {label:Ui.text('Sound'),value:Ui.text(sound),current:sound,choices:['On','Reduced','Off'],
                 choose:function(v){host.setPref('snoopySound',v);}}
            ].concat(Object.keys(packs).map(function(key){
                var state=info(key);
                return {group:key==='theater' ? Ui.text('Optional Data') : '',label:Ui.text(packs[key]),page:'saver:snoopy:'+key,value:state.busy ? function(){
                    var mb=info(key).usedMB;
                    return mb>0 ? diskSize(mb) : '';
                } : state.usedMB>0 ? diskSize(state.usedMB) : ''};
            }))};
        }
        if (id.indexOf('saver:snoopy:')===0) {
            var key=id.slice('saver:snoopy:'.length), state=info(key), title=Ui.text(packs[key]);
            var dataName=key==='extra' ? Ui.text('Additional Data') : title;
            return {title:title,illustration:'saver:snoopy',rows:[
                {label:state.busy ? Ui.text('Cancel Download') : Ui.text(state.ready ? 'Delete %1' : 'Download %1',dataName),
                 busy:state.deleting,readOnly:state.deleting,destructive:state.ready && !state.busy,
                 act:function(){
                    if (!source || source.available === false) {host.saverMessage('Screen saver downloads aren’t available on this TV.');return;}
                    if (state.busy) source.cancelPackage(key);
                    else if (state.ready) host.askDeleteSnoopyPackage(key);
                    else if (key!=='base' && !source.installed) host.saverMessage('Download the base scenes for “Snoopy” first.');
                    else source.startPackage(key);
                 }},
                {group:Ui.text('Information'),label:Ui.text('Status'),plain:true,readOnly:true,busy:state.busy,
                 value:state.busy ? function(){return Ui.text('%1% complete',source.percentages[key] || 0);}
                                  : Ui.text(state.ready ? 'Downloaded' : 'Not Downloaded')},
                {label:Ui.text('Size'),plain:true,readOnly:true,
                 value:source ? diskSize(state.ready ? state.usedMB : state.sizeMB) : Ui.text('Unavailable')}
            ]};
        }
        if (id==='saver:photos') return {title:Ui.text('Memories & Slideshows'),illustration:'saver:photos',rows:[
            {label:Ui.text('Preview'),act:function(){host.tryScreenSaver('Memories & Slideshows');}},
            {label:Ui.text('Photo Folder'),note:Ui.text('Use File Sharing to add photos to the “photos” folder for slideshows.'),readOnly:true}
        ]};
        var aerials = saver.aerials;
        if (id==='saver:aerial-data') {
            aerials.loadCatalog();
            var files = Object.keys(aerials.installed).map(function(key) {
                var entry = aerials.entry(key);
                aerials.thumbnails(entry.group);
                return {key:key, label:aerials.title(entry), bytes:aerials.installed[key].bytes,
                        automatic:aerials.installed[key].automatic};
            });
            files.sort(function(a,b) { return b.bytes-a.bytes || a.label.localeCompare(b.label); });
            return {title:Ui.text('Aerial Data'),rows:[
                {label:Ui.text('Delete All Aerials'),destructive:true,readOnly:!files.length || aerials.deleting,
                 busy:aerials.deleting,act:function(){host.askDeleteAerial('');}}
            ].concat(files.map(function(file, index) {
                return {group:index === 0 ? Ui.text('Downloaded') : '', label:file.label,
                        value:diskSize(file.bytes / 1e6),storageAction:true,
                        artworkId:file.key,
                        note:file.automatic ? Ui.text('This aerial was downloaded automatically and can be replaced.') : '',
                        thumbnail:function(){return aerials.thumbnail(file.key);},
                        readOnly:aerials.deleting,act:function(){host.askDeleteAerial(file.key);}};
            }))};
        }
        return {title:Ui.text('Aerials'),illustration:'saver:aerials',rows:[
            {label:Ui.text('Preview'),act:function(){host.tryScreenSaver('Aerials');}},
            {label:Ui.text('Choose Aerials'),disclosure:true,act:host.chooseAerials,
             note:Ui.text('Choose the aerials you want to see.')},
            {label:Ui.text('Aerial Data'),value:diskSize(aerials.bytes / 1e6),page:'saver:aerial-data'},
            {label:Ui.text('Download Frequency'),value:Ui.text(aerials.frequency),current:aerials.frequency,
             choices:aerials.frequencies,illustration:'saver:aerials',
             note:Ui.text('Choose how often new aerials are downloaded automatically.'),
             choiceNote:function(){return Ui.text('Choose how often new aerials are downloaded automatically.');},
             choose:function(value){host.setPref('saverAerialFrequency',value);}}
        ]};
    }
    function accessibilityPage(id) {
        var opts = Accessibility.options;
        function toggle(key, group, note) {
            return {label:Accessibility.label(key), group:group || "", note:note || "",
                    value:host.onOff(!!opts[key]), act:function(){host.setAccessibility(key, !opts[key]); host.refreshSettings();}};
        }
        function choice(key, title, values, fallback) {
            var value = opts[key] || fallback;
            return {label:Ui.text(title), value:Ui.text(value), choices:values, current:value,
                    choose:function(v){host.setAccessibility(key, v);}};
        }
        function hoverColor(key, title) {
            var item = choice(key,title,["Default"].concat(Object.keys(Accessibility.colors)),"Default");
            item.choiceColor = function(name) {return Accessibility.colors[name] || "#000000";};
            item.largeChip = true;
            return item;
        }
        var hoverNote = Ui.text("Display a large-text view for items you focus on.");
        if (id === "ax:main") return {title:Ui.text("Accessibility"), rows:[
            {group:Ui.text("Vision"), label:Accessibility.label("hover"), value:host.onOff(Accessibility.hover),
             note:hoverNote, page:"ax:hover"},
            {label:Ui.text("Display & Text Size"), page:"ax:display"},
            {label:Ui.text("Motion"), page:"ax:motion"},
            toggle("mono",Ui.text("Hearing")),
            {group:Ui.text("General"), label:Ui.text("Accessibility Shortcut"), page:"ax:shortcuts",
             value:Accessibility.shortcuts.length===1 ? Accessibility.label(Accessibility.shortcuts[0]) : host.onOff(Accessibility.shortcuts.length>0),
             note:Ui.text("Choose accessibility features to use in Control Center.")}
        ]};
        if (id === "ax:display") return {title:Ui.text("Display & Text Size"), rows:[
            toggle("bold",Ui.text("Text")),
            {label:Ui.text("Text Size"),page:"ax:size"},
            toggle("opaque",Ui.text("Contrast"),Ui.text("Improve contrast by reducing transparency and blurs on some backgrounds to increase legibility.")),
            toggle("contrast","",Ui.text("Increase color contrast between app foreground and background colors.")),
            {label:Ui.text("Focus Style"), value:Ui.text(opts.focus ? "High Contrast" : "Default"),
             choices:["Default","High Contrast"],current:opts.focus ? "High Contrast" : "Default",
             choose:function(v){host.setAccessibility("focus",v==="High Contrast");}}
        ]};
        if (id === "ax:motion") return {title:Ui.text("Motion"),rows:[toggle("reduced")]};
        if (id === "ax:hover") return {title:Ui.text("Hover Text"),rows:[
            toggle("hover","",hoverNote),
            Object.assign(choice("position","Display Mode",Accessibility.positions,"Top"), {group:Ui.text("Text")}),
            choice("speed","Scrolling Speed",Accessibility.speeds,"Default"),
            {label:Ui.text("Font"), page:"ax:font", value:opts.family || Ui.text("Default")},
            {label:Ui.text("Text Size"),value:Ui.text("%1 pt",opts.points || 80),page:"ax:points"},
            Object.assign(hoverColor("foreground","Text Color"), {group:Ui.text("Colors")}),
            hoverColor("background","Background Color"),
            {label:Ui.text("Background Opacity"),value:(opts.alpha || 85)+"%",page:"ax:alpha"},
            hoverColor("border","Border Color")
        ]};
        if (id === "ax:font") {
            // Enumerate only on this page. Preview each installed family in its own face.
            var families = Qt.fontFamilies().filter(function(f) {
                return f && !/^[@.]/.test(f) && f.indexOf("Shelf UI ") !== 0;
            });
            var current = families.indexOf(opts.family)>=0 ? opts.family : "";
            return {title:Ui.text("Font"), fontList:true, rows:[""].concat(families).map(function(f) {
                return {label:f || Ui.text("Default"), family:f, checked:f===current,
                        pick:function(){host.setAccessibility("family",f);}};
            })};
        }
        if (id === "ax:shortcuts") return {title:Ui.text("Accessibility Shortcut"), rows:Accessibility.features.map(function(f){
            var selected = Accessibility.shortcuts.indexOf(f.key) >= 0;
            return {group:f.key==="hover" ? Ui.text("Control Center") : "",label:Ui.text(f.label),
                    checked:selected, note:f.key==="hover" ? hoverNote : "",act:function(){
                host.setAccessibility("shortcuts",selected ? Accessibility.shortcuts.filter(function(k){return k!==f.key;})
                                                           : Accessibility.shortcuts.concat([f.key]));
                host.refreshSettings();
            }};
        })};
        if (id!=="ax:size" && id!=="ax:points" && id!=="ax:alpha") return accessibilityPage("ax:main");
        return {title:Ui.text(id==="ax:alpha" ? "Background Opacity" : "Text Size"),
                adjustment:id.slice(3),rows:[{label:"",readOnly:true}]};
    }

    function restrictionPage(id) {
        var access=host.access, on=access.enforced;
        if (id==="restricted-apps") {
            var apps=host.candidates.filter(function(a){
                return [Cat.SETTINGS_ID, Cat.OWN_ID, Cat.ESCAPE_ID, "airplay", "com.palm.app.settings", "com.webos.app.quicksettings"].indexOf(a.id)<0;
            }).map(function(a){
                var label=Ui.appName(a);
                return {label:label, sortKey:AppNameOrder.key(label), value:Ui.text(access.lockedApp(a.id) ? "Block" : "Allow"),
                        act:function(){access.toggleApp(a.id);}};
            }).sort(function(a,b){return a.sortKey.localeCompare(b.sortKey) || a.label.localeCompare(b.label);});
            if (!apps.length) apps.push({label:Ui.text("No Apps Available"),plain:true,readOnly:true});
            apps[0].group=Ui.text("Specific Apps");
            return {title:Ui.text("Restrict Applications"),rows:apps};
        }
        var rows=[
            {group:Ui.text("Parental Controls"),label:Ui.text("Restrictions"),value:host.onOff(on),
                act:function(){access.prompt(on ? "off" : "create");}},
            {label:Ui.text("Change Passcode"),act:function(){access.prompt("change");}},
            {label:Ui.text("Reset"),act:function(){
                dialog.prepare(Ui.text("Reset Restrictions?"),Ui.text("All apps and changes will be allowed. Your passcode will be kept."),
                               Ui.text("Reset"),"destructive",function(){access.update({});});
                dialog.present(false);
            }},
            {group:Ui.text("Limit Usage"),label:Ui.text("Apps"),page:"restricted-apps",
             value:(access.rules.apps || []).length ? Ui.text("Restricted") : ""}
        ];
        function change(key,label,group) {
            rows.push({group:group || "",label:Ui.text(label),value:Ui.text(access.rules[key] ? "Restrict" : "Allow"),
                       act:function(){access.toggle(key);}});
        }
        change("deleteApps","Deleting Apps",Ui.text("Allow Changes"));
        change("profiles","Profiles");
        change("launcher","Launcher Settings");
        change("reset","Reset tvOS Suite");
        if (!on) rows.slice(1).forEach(function(row){row.readOnly=row.dimmed=true;});
        return {title:Ui.text("Restrictions"),rows:rows};
    }

    function pageFor(id) {
        if (id==="restrictions" || id==="restricted-apps") return restrictionPage(id);
        if (id.indexOf("ax:") === 0) return accessibilityPage(id);
        if (/^(about|maintenance|backups|speaker-component|updates)$/.test(id)) {
            var page = maintenance.pageFor(id);
            if (page) return page;
        }
        if (id==='saver' || id.indexOf('saver:')===0) return saverPage(id);
        if (id==='remote') {
            var mappings=[];
            if (host.supports('remote') || host.homeChooserInstalled) {
                var allowed=host.remoteAvailable;
                var hints=['Siri Remote','LG Magic Remote'];
                var remoteHint=host.prefs.buttonHint || 'LG Magic Remote';
                mappings.push({group:Ui.text('Remote'),label:Ui.text('Button Hint'),value:remoteHint,
                    choices:allowed ? hints : null,current:remoteHint,format:function(v){return v;},
                    act:function(){host.requireDefaultHome();},
                    choose:function(v){if (host.requireDefaultHome()) host.setPref('buttonHint',v);}});
                mappings.push({label:Ui.text('Replace Volume Slider'),value:host.onOff(allowed && host.prefs.replaceVolumeSlider!==false),
                    act:function(){if (!host.requireDefaultHome()) return;host.setPref('replaceVolumeSlider',host.prefs.replaceVolumeSlider===false);host.refreshSettings();}});
                mappings.push({label:Ui.text('Disable Pointer'),value:host.onOff(allowed && host.prefs.disablePointer===true),
                    note:Ui.text('Shaking the LG Magic Remote or scrolling the wheel won’t show the pointer.'),
                    act:function(){if (!host.requireDefaultHome()) return;host.setPref('disablePointer',host.prefs.disablePointer!==true);host.refreshSettings();}});
                mappings.forEach(function(row){row.restriction='launcher';});
                mappings.push({label:Ui.text('Button Customizations'),page:'remote-buttons'});
            }
            if (host.onTv) host.sources.forEach(function(d,index) {
                var pref = host.sourcePref(d.id), name = pref.name || d.label;
                mappings.push({group:index===0 ? Ui.text('Input Sources') : '', label:name,
                    value:host.sourceVisibilityLabel(pref.mode), page:'source:' + d.id, glyph:'tv',
                    note:Ui.text(d.connected ? '“%1” is connected.' : '“%1” is disconnected.', name)});
            });
            return {title:Ui.text('Remote and Devices'),rows:mappings};
        }
        if (id==='remote-buttons') {
            var buttons=[], enabled=host.remoteAvailable;
            ['home','settings'].forEach(function(button) {
                var cfg=host.remote.remoteButton(button);
                buttons.push({group:Ui.text(button==='home' ? 'Home Button' : 'Settings Button'),
                    label:Ui.text('Customize Button'),value:host.onOff(enabled && cfg.enabled),
                    act:function(){if (host.requireDefaultHome()) host.remote.configureButton(button,'enabled',!cfg.enabled);}});
                ['single','long','double'].forEach(function(key){
                    buttons.push({label:Ui.text(({single:'Single Press',long:'Long Press',double:'Double Press'})[key]),
                        hidden: !enabled || !cfg.enabled,
                        current:cfg[key],value:host.remote.remoteActionLabel(cfg[key]),choices:host.remote.remoteActions,
                        format:host.remote.remoteActionLabel,choose:function(v){if (host.requireDefaultHome()) host.remote.configureButton(button,key,v);}});
                });
            });
            buttons.forEach(function(row){row.restriction='launcher';});
            return {title:Ui.text('Button Customizations'),rows:buttons};
        }
        if (id==='network') return networkPage();
        if (id==='system') return systemPage();
        if (id==='airplay-home') return airPlayHomePage();
        if (id==='companion-entities') return companionEntityList();
        if (id.indexOf('companion-entity:') === 0) return companionEntityPage(id.slice(17));
        if (id.indexOf('companion-accessory:') === 0) return companionAccessoryPage(id.slice(20).split(':'));
        if (id === 'top') {
            var sections = [
                { label: Ui.text('General'), page: 'preferences' },
                { label: Ui.text('Profiles and Accounts'), page: 'accounts' },
                { label: Ui.text('Video and Audio'), page: 'av' },
                { label: Ui.text('Screen Saver'), page: 'saver' }
            ];
            if (host.supports('airplay') || host.supports('companion'))
                sections.push({ label: Ui.text('AirPlay and Home'), page: 'airplay-home' });
            if (host.onTv || host.supports('remote')) sections.push({ label: Ui.text('Remote and Devices'), page:'remote' });
            sections.push({ label: Ui.text('Accessibility'), page:'ax:main' });
            sections.push({ label: Ui.text('Apps'), page: 'apps', glyph: 'apps' });
            if (host.onTv) sections.push({ label: Ui.text('Network'), page:'network' });
            if (host.onTv || host.companionAddress || host.previewReturn) sections.push({ label: Ui.text('System'), page: 'system', glyph: 'system' });
            sections.push({ label: Ui.text('Power Off'), act: host.requestStandby });
            return { title: Ui.text('Settings'), rows: sections };
        }
        if (id === 'accounts') {
            var people=host.profiles, rows=[];
            if (people.length>1) {
                rows.push({label:Ui.text('Switch Current Profile'), value:people[host.activeProfile].name, page:'profile-switch'});
                rows.push({label:Ui.text('Choose Profile On Wake'),restriction:'profiles', value:host.onOff(host.prefs.showProfilePicker!==false),
                    act:function(){host.setPref('showProfilePicker',host.prefs.showProfilePicker===false); host.refreshSettings();}});
            }
            people.forEach(function(person,index) {
                rows.push({group:index===0 ? Ui.text('Default') : index===1 ? Ui.text('Additional') : '',
                           label:person.name, page:'profile:'+index});
            });
            rows.push({label:Ui.text(people.length ? 'Add New Profile' : 'Add Default Profile'),
                       group:people.length===1 ? Ui.text('Additional') : '', disclosure:true,
                       act:function(){host.showProfiles(false,-1);}});
            return {title:Ui.text('Profiles and Accounts'),rows:rows};
        }
        if (id==='profile-switch') {
            return {title:Ui.text('Switch Current Profile'),rows:host.profiles.map(function(person,index){
                return {label:person.name,checked:index===host.activeProfile,act:function(){
                    host.switchProfile(index);
                    host.settingsKey(Qt.Key_Back,true);
                }};
            })};
        }
        if (id.indexOf('profile:')===0) {
            var owner=Number(id.slice(8)), person=host.profiles[owner];
            if (!person) return {title:'',rows:[]};
            var details=[
                {group:Ui.text('Profile Details'),label:Ui.text('Name'),value:person.name,disclosure:true,
                 act:function(){host.showProfiles(false,owner,'name');}},
                {label:Ui.text('Image'),disclosure:true,act:function(){host.showProfiles(false,owner,'image');}}
            ];
            if (owner>0) details.push({label:Ui.text('Delete Profile'),destructive:true,act:function(){host.askDeleteProfile(owner);}});
            return {title:person.name,rows:details};
        }
        if (id === 'audioOutput' || id === 'airplaySpeakers') {
            var device=host.deviceStatus, picker=id==='airplaySpeakers';
            var routes=(picker ? device.pickerRoutes : device.localRoutes).map(function(route) {
                return {label:route.label, audioGlyph:device.outputGlyph(route.id), audioChoice:picker, audioRoute:picker ? route.id : "", audioDevice:device,
                    checked:picker ? device.outputChecked(route.id) : device.localEnabled && route.id===device.activeOutput,
                    note:picker ? '' : Ui.text('Play audio through %1.',route.label),
                    busy:device.outputPending(route.id), act:function(){
                        if (picker) { device.chooseOutputId(route.id); return; }
                        ++host.audioCheck;
                        host.selectingAirPlay=false;
                        if (route.id!==device.activeOutput || !device.localEnabled) device.chooseOutputId(route.id);
                        host.refreshSettings();
                    }};
            });
            if (!routes.length) routes.push({label:Ui.text(device.readingAudio ? 'Loading…' : 'Unavailable'),readOnly:true,busy:device.readingAudio});
            if (picker) {
                if (routes.length>1 && device.activeOutput===device.pickerRoutes[0].id) routes[1].speakerGap=true;
                return {title:'AirPlay',rows:routes};
            }
            routes[0].group=Ui.text('Default Audio Output');
            if (!host.supports("airplay")) return {title:Ui.text('Audio Output'),rows:routes};
            var temporary=Ui.text('Choose speakers for temporary AirPlay playback.');
            routes.push({label:'AirPlay',audioGlyph:'audio',checked:device.remoteOutputs.length>0,note:temporary,
                act:host.selectAirPlayOutput});
            var selected=device.speakers.filter(function(r){return device.outputChecked(r.id);});
            routes.push({label:Ui.text('Speakers'),page:'airplaySpeakers',hidden:!host.selectingAirPlay && !selected.length && !device.connectingOutputs.length,
                value:selected.map(function(r){return r.label;}).join(', ') || Ui.text('Select'),note:temporary});
            return {title:Ui.text('Audio Output'),rows:routes};
        }
        if (id === 'av') return { title: Ui.text('Video and Audio'), rows: [
            { group: Ui.text('Audio'), label: Ui.text('Audio Output'), page:'audioOutput',
              value:function(){return host.deviceStatus.outputLabel();} },
            { label: Ui.text('Navigation Clicks'), value: host.onOff(host.prefs.navigationClicks !== false),
              act: function () { host.setPref('navigationClicks', host.prefs.navigationClicks === false); host.refreshSettings(); } },
            { label: Ui.text('Sound Effects and Music'), value: host.onOff(host.prefs.soundEffectsAndMusic !== false),
              act: function () { host.setPref('soundEffectsAndMusic', host.prefs.soundEffectsAndMusic === false); host.refreshSettings(); } }
        ] };
        if (id === 'legal') return { title: Ui.text('Legal'), rows: [
            { label:Ui.text('Project Information'), disclosure:true, act:host.openLegal },
            { label:Ui.text('License'), disclosure:true, act:function() { host.openLegal('license'); } }
        ] };
        if (id === 'privacy') return { title: Ui.text('Privacy & Security'), rows: [
            { label: Ui.text('Reduce Tracking'), hidden: !host.supports('privacy'), value: host.privacySaving ? '' : host.onOff(host.privacyEnabled),
              note: Ui.text('Limit ads, viewing activity tracking, and diagnostic uploads. Turning this off preserves the privacy settings already applied.'),
              busy: host.privacySaving, readOnly: host.privacySaving, act: host.togglePrivacy },
            { group:Ui.text('Analytics'), label:Ui.text('Share tvOS Suite Analytics'), page:'analytics',
              value:host.analyticsMode==='full' ? Ui.text('Full Analytics') : host.analyticsMode==='limited' ? Ui.text('Limited Analytics') : Ui.text('Off') },
            { label:Ui.text('Analytics Logs'), page:'analyticsLogs',
              note:host.analyticsLogs ? host.analyticsLogs.directory : '', pathNote:true },
            { label:Ui.text('About Analytics & Privacy'), disclosure:true, act:host.openLegal }
        ] };
        if (id === 'analytics') return { title: Ui.text('Share tvOS Suite Analytics'), rows: [
            { label:Ui.text('Full Analytics'), checked:host.analyticsMode==='full', act:function(){host.setAnalytics('full');} },
            { label:Ui.text('Limited Analytics'), checked:host.analyticsMode==='limited', act:function(){host.setAnalytics('limited');} },
            { label:Ui.text('Off'), checked:host.analyticsMode==='off', act:function(){host.setAnalytics('off');} }
        ] };
        if (id === 'analyticsLogs') {
            var logs = host.analyticsLogs;
            var files = logs ? logs.files.map(function(file) {
                var bytes = logs.sizes && logs.sizes[file];
                return {label:file, storageAction:true, readOnly:host.managingAnalytics,
                        value:bytes === undefined ? '' : bytes < 1000 ? bytes+' B' :
                              bytes < 1e6 ? (bytes/1000).toFixed(1)+' KB' : (bytes/1e6).toFixed(1)+' MB',
                        act:function(){host.askDeleteLog(file);}};
            }) : [];
            var clear = {label:Ui.text('Delete All Analytics Data'), destructive:true,
                         readOnly:!files.length || host.managingAnalytics, busy:host.managingAnalytics,
                         act:function(){host.askDeleteLog('');}};
            if (!files.length) files.push({label: Ui.text(logs ? 'No Analytics Logs' : host.managingAnalytics ? 'Loading…' : 'Try again later.'),
                                           plain:true, readOnly:true});
            files[0].group = Ui.text('Files');
            return {title:Ui.text('Analytics Logs'), rows:[clear].concat(files)};
        }
        if (id === 'preferences') return { title: Ui.text('General'), rows: [
            { label: Ui.text('About'), page: 'about' },
            { label: Ui.text('Appearance'), value: Ui.text(host.prefs.appearance || 'Automatic'),
              note: Ui.text('Change the appearance of backgrounds and menus.'),
              choices: ['Automatic', 'Light', 'Dark'], current: host.prefs.appearance || 'Automatic',
              choiceNote: function () { return Ui.text('Select Light or Dark to change the appearance of backgrounds and menus. Select Automatic to change the appearance to Dark at night, and Light during the day.'); },
              choose: function (v) { host.setPref('appearance', v); } },
            { label: Ui.text("Restrictions"), page:"restrictions", value:host.onOff(host.access.enforced) },
            { label: Ui.text('Privacy & Security'), page: 'privacy' },
            { label: Ui.text('Legal'), page: 'legal' },
            { group: Ui.text('Language & Region'), label: Ui.text('Language'), value: Ui.localizedLanguageName(Ui.language),
              illustration: 'globe', choices: Messages.languageChoices(Ui.language),
              current: !host.prefs.uiLanguage || host.prefs.uiLanguage === 'auto' ? 'auto' : Ui.language,
              format: function (tag) { return Ui.languageName(tag); },
              formatDetail: function (tag) {
                  var translation = Ui.localizedLanguageName(tag === 'auto' ? Messages.resolve('auto', host.tvLanguage) : tag);
                  return tag === Ui.language || translation === Ui.languageName(tag) ? '' : translation;
              },
              choose: function (tag) { host.setPref('uiLanguage', tag); host.applyLocale(); } },
            { label: Ui.text('Region'), value: host.regionLabel(Regions.code(host.prefs.tmdbRegion) || 'auto'),
              choices: Regions.choices(Locale.effectiveRegion(host.prefs, host.tvRegion), Ui.language),
              current: Regions.code(host.prefs.tmdbRegion) || 'auto', format: host.regionLabel,
              choose: function (code) { host.setPref('tmdbRegion', code); host.applyLocale(); } },
            { label: Ui.text('Time Format'), value: Locale.use12Hour(host.prefs, host.tvTimeFormat) ? Ui.text('12-Hour') : Ui.text('24-Hour'),
              act: function () { host.setPref('clockMode', Locale.use12Hour(host.prefs, host.tvTimeFormat) ? '24' : '12'); clockDisplay.update(); host.refreshSettings(); } },
            { group: Ui.text('Device'), label: Ui.text('Open System Settings'), disclosure: true, act: host.openTvSettings },
            { label: Ui.text('Open System Home Screen'), disclosure: true, act: host.openSystemHome },
            { label: Ui.text('Restart Device'), act: host.restartDevice,
              busy: host.restartingDevice, readOnly: host.restartingDevice }
        ] };
        if (id.indexOf('source:') === 0) {
            var sourceId = id.slice(7), d = host.sources.filter(function (item) { return item.id === sourceId; })[0];
            if (!d) return { title: Ui.text('Input Sources'), rows: [] };
            var pref = host.sourcePref(sourceId), mode = pref.mode || 'Automatic';
            var currentIcon = Cat.inputIcon(pref.icon) ? pref.icon : 'default';
            var inputName = function(key) { return Ui.text(Cat.inputIcons[key] || 'Default'); };
            return { title: pref.name || d.label, rows: [
                { label: Ui.text('Visibility'), value: host.sourceVisibilityLabel(mode), glyph: 'tv', note: Ui.text('Automatic shows this input while a device is connected.'),
                  choices: ['Automatic', 'On', 'Off'], current: mode, format: host.sourceVisibilityLabel,
                  choose: function (v) { host.changeSource(sourceId, 'mode', v); } },
                { label: Ui.text('Rename'), value: pref.name || d.label, glyph: 'tv', note: Ui.text('Leave blank to use the system name.'),
                  input: { title: Ui.text('Rename Input'), text: pref.name || d.label, limit: 64,
                      save: function (value) { host.changeSource(sourceId, 'name', value); } } },
                { label: Ui.text('Icon'), value: inputName(currentIcon), current: currentIcon,
                  choices: ['default'].concat(Object.keys(Cat.inputIcons)), format: inputName,
                  choiceImage: Cat.inputIcon,
                  choose: function (key) { host.changeSource(sourceId, 'icon', key === 'default' ? '' : key); } }
            ] };
        }
        if (id === 'lg-apps') {
            var systemApps = settingsAppRows(true);
            if (!systemApps.length) systemApps.push({ label: Ui.text('No Apps Available'), plain: true, readOnly: true });
            return { title: Ui.text('More System Apps'), rows: systemApps };
        }
        if (id === 'apps') {
            var destination = host.prefs.settingsDestination || 'Launcher Settings';
            var launcherHint = Ui.text('Press and hold the Settings app to open Launcher Settings.');
            var rows = [
                { label: Ui.text('Settings App'), restriction:'launcher', value: Ui.text(destination),
                  note: Ui.text('Choose what the Settings app opens.'),
                  choices: ['System Settings', 'Quick Settings', 'Launcher Settings'], current: destination,
                  choiceNote: function (v) { return v === 'Launcher Settings' ? '' : launcherHint; },
                  choose: function (v) {
                      if (host.setPref('settingsDestination', v) === false) return;
                      if (destination === 'Launcher Settings' && v !== 'Launcher Settings')
                          dialog.alert(Ui.text('Launcher Settings'), launcherHint);
                  } }
            ];
            if (host.onTv) rows.push({ group: Ui.text('Icon Sources'), label: Ui.text('Update Icon Resources'), glyph: 'apps',
                note: Ui.text('Update icons from the App Store and those included with tvOS Suite.'), busy: refreshTask.busy || !!host.fetchingPack,
                readOnly: refreshTask.busy || !!host.fetchingPack, act: host.updateIconResources });
            rows.push(
                { group: host.onTv ? '' : Ui.text('Icon Sources'), label: Ui.text('App Store'), value: host.onOff(host.prefs.storeIcons !== false), glyph: 'apps',
                  note: Ui.text('Use icons from the App Store.'),
                  act: function () { host.setPref('storeIcons', host.prefs.storeIcons === false); host.updateApps(); host.refreshSettings(); } },
                { label: Ui.text('Built-in'), value: host.onOff(host.prefs.layeredArtwork !== false), glyph: 'look',
                  note: Ui.text('Use the icons included with tvOS Suite.'),
                  act: function () { host.setPref('layeredArtwork', host.prefs.layeredArtwork === false); host.updateApps(); host.refreshSettings(); } }
            );
            var state = host.tmdbState || "missing";
            var setup = state === "missing", checking = state === "checking";
            var review = state === "invalid" || state === "offline";
            rows.push({
                group:Ui.text('Top Shelf'), label:'TMDB', glyph:'shelf',
                value:checking ? '' : setup ? Ui.text('Set Up') : review ? Ui.text('Review') : host.onOff(!host.prefs.tmdbOff),
                disclosure:setup || review, busy:checking, readOnly:checking,
                note:Ui.text("Use TMDB to show artwork and details for movies and TV shows on the Home Screen."),
                act:function() {
                    if (setup || review) {
                        var message = state === "offline" ? Ui.text("Couldn’t connect to TMDB. Your API key will be checked again later.") :
                            (setup ? Ui.text("Get an API key at %1.", "themoviedb.org/settings/api") :
                             Ui.text("The TMDB API key is invalid. Check your key at %1.", "themoviedb.org/settings/api")) +
                            "\n\n" + Ui.text("Use File Sharing to save your API key as %1.", "config/tmdb.key");
                        dialog.alert(Ui.text(setup ? "Set Up TMDB" : "Review TMDB Settings"), message);
                    } else if (!checking) host.toggleTmdb();
                }
            });
            var appRows = settingsAppRows(false);
            if (appRows.length) appRows[0].group = Ui.text('Applications');
            rows = rows.concat(appRows);
            if (host.onTv || host.previewReturn)
                rows.push({ group: Ui.text('System'), label: Ui.text('More System Apps'), page: 'lg-apps', glyph: 'tv' });
            return { title: Ui.text('Apps'), rows: rows };
        }
        if (id.indexOf('app:') === 0) return appPage(id.slice(4));
        return { title: Ui.text('System'), rows: [] };
    }

    function systemPage() {
        return { title: Ui.text('System'), rows: [
            { group: Ui.text('Info'), label: Ui.text('Help'), disclosure: true, act: maintenance.showHelp },
            { group: Ui.text('Maintenance'), label: Ui.text('Software Updates'), page: 'updates' },
            { label: Ui.text('Reset'), restriction:'reset', disclosure: true,
              readOnly: !!maintenance.job, act: maintenance.resetOptions },
            { label: Ui.text('Restart'),
              act: function(){ maintenance.beginOperation("restart-launcher"); }, readOnly: !!maintenance.job },
            { group: Ui.text('Administration'), label: Ui.text('Manage Launcher'), page: 'maintenance' }
        ] };
    }

    function airPlayHomePage() {
        var rows = [], page = { title: Ui.text('AirPlay and Home'), rows: rows };
        if (host.supports('airplay')) rows.push(maintenance.speakerRow());
        if (!host.supports('companion')) return page;
        var config = host.companionSettings;
        var locked = !host.companionSettingsReady || host.companionSaving;
        rows.push({ group: Ui.text('Home'), label: Ui.text('Home Assistant Integration'),
            value: host.onOff(config.enabled), readOnly: locked, act: host.toggleCompanion,
            note: Ui.text('Use the companion Home Assistant integration to access cameras and scenes and send notifications to this device.') });
        rows.push(
            { label: Ui.text('Status'), hidden: !config.enabled, readOnly: true,
              value: Ui.text(!config.paired ? 'Not Paired' : config.connected ? 'Connected' : 'Not Connected') },
            { label: Ui.text('Cameras and Scenes'), hidden: !config.enabled || !config.paired, page: 'companion-entities',
              value: String(host.companionCameras.length + host.companionScenes.length) },
            { label: Ui.text('Unpair'), destructive: true, hidden: !config.enabled || !config.paired, readOnly: locked,
              act: host.askUnpairCompanion }
        );
        return page;
    }

    function entityRow(item, group, page) {
        return {group: group, label: item.title, detail: item.title === item.id ? '' : item.id,
                symbol: item.symbol, twoLine: true, page: page};
    }

    function companionEntityList() {
        function group(items, heading, emptyLabel) {
            if (!items.length) return [{group: Ui.text(heading), label: Ui.text(emptyLabel), plain: true, readOnly: true}];
            return items.map(function(item,index) {
                return entityRow(item, index === 0 ? Ui.text(heading) : '', 'companion-entity:' + item.id);
            });
        }
        return {title: Ui.text('Cameras and Scenes'), twoLineRows: true, rows:
            group(host.companionCameras, 'Cameras', 'No Cameras').concat(group(host.companionScenes, 'Scenes', 'No Scenes'))};
    }

    function companionEntityPage(id) {
        var camera = id.indexOf('camera.') === 0;
        var entity = (camera ? host.companionCameras : host.companionScenes).filter(function(item){return item.id === id;})[0];
        if (!entity) return {title: Ui.text('Cameras and Scenes'), rows: []};
        var icons = camera ? HomeAppearance.cameraIcons : HomeAppearance.sceneIcons;
        function colorName(value) { return Ui.text(HomeAppearance.label(HomeAppearance.colors, value)); }
        var rows = [
            companionRenameRow(entity),
            companionIconRow(entity, icons)
        ];
        if (camera) {
            rows.push({label: Ui.text('Room'), value: entity.room || Ui.text('Unnamed Room'),
                input: {title: Ui.text('Room'), text: entity.room || '', limit: 64,
                    save: function(value) { host.updateCompanionEntity(id, 'room', value.trim()); }}});
            var nearby = Ui.text('Nearby Accessories');
            if (!entity.accessories.length) rows.push({group: nearby, label: Ui.text('None'), plain: true, readOnly: true});
            entity.accessories.forEach(function(accessory, index) {
                rows.push(entityRow(accessory, index === 0 ? nearby : '', 'companion-accessory:' + id + ':' + accessory.id));
            });
        } else rows.push({label: Ui.text('Color'), value: colorName(entity.tint),
            choices: HomeAppearance.colors.map(function(entry){return entry[0];}), current: entity.tint,
            format: colorName, choiceColor: function(value){return value;},
            choose: function(value){host.updateCompanionEntity(id, 'color', value);}});
        return {title: entity.title, rows: rows};
    }

    function companionRenameRow(entity) {
        return {label: Ui.text('Rename'), value: entity.title,
            note: Ui.text('Leave blank to use the Home Assistant name.'),
            input: {title: Ui.text('Rename'), text: entity.title, limit: 64,
                save: function(value) {
                    host.updateCompanionEntity(entity.id, 'name', value === entity.originalTitle ? '' : value);
                }}};
    }

    function companionIconRow(entity, icons) {
        function iconName(value) { return Ui.text(HomeAppearance.label(icons, value)); }
        return {label: Ui.text('Icon'), value: iconName(entity.symbol),
            choices: icons.map(function(entry){return entry[0];}), current: entity.symbol,
            format: iconName, choiceSymbol: function(value){return value;},
            choose: function(value){host.updateCompanionEntity(entity.id, 'icon', value);}};
    }

    function companionAccessoryPage(ids) {
        var camera = host.companionCameras.filter(function(item){return item.id === ids[0];})[0];
        var entity = camera && camera.accessories.filter(function(item){return item.id === ids[1];})[0];
        if (!entity) return {title: Ui.text('Nearby Accessories'), rows: []};
        var types = HomeAppearance.accessoryTypes;
        function typeName(value) {
            // Light also names the light appearance in English.
            if (value === 'light' && Ui.language !== 'en') return Ui.text('Accessory Light');
            return Ui.text(types[value].label);
        }
        return {title: entity.title, rows: [
            companionRenameRow(entity),
            {label: Ui.text('Accessory Type'), value: typeName(entity.type), current: entity.type,
             choices: Object.keys(types), format: typeName, choiceSymbol: function(value) { return types[value].icons[0][0]; },
             choose: function(value) { host.updateCompanionEntity(entity.id, 'type', value); }},
            companionIconRow(entity, types[entity.type].icons)
        ]};
    }

    function appPage(id) {
        var app = host.candidates.filter(function (a) { return a.id === id; })[0];
        if (!app) return { title: Ui.text('Apps'), rows: [] };
        var hidden = host.isHidden(app.id);
        var rows = [
            { label: Ui.text('Visibility'), value: host.visibilityLabel(!hidden),
              act: function () { host.setHidden(app.id, !hidden); host.updateApps(); host.refreshSettings(); } }
        ];
        if (host.runningIds.indexOf(app.id) >= 0 && !app.builtin) rows.push({ label: Ui.text('Quit App'), note: Ui.text('%1 is running. Press OK to quit it.', Ui.appName(app)),
            act: function () { host.quitApp(app); } });
        if (host.deletable(app)) rows.push({ label: Ui.text('Delete App'), destructive: true,
            note: Ui.text('Delete “%1” and its data from this TV.', Ui.appName(app)),
            act: function () { host.askDelete(app, false); } });
        rows.push({ group: Ui.text('Info'), label: Ui.text('Icon Source'), readOnly: true, plain: true, value: function () { return Ui.text(view.iconSourceFor(id)); } });
        rows.push({ label: Ui.text('Top Shelf'), readOnly: true, plain: true, value: function () { return Ui.text(host.shelfSourceFor(app)); } });
        var metadata = (host.installed && host.installed[id]) || {};
        function addInfo(key, value) {
            if (value !== undefined && value !== null && value !== '')
                rows.push({label: Ui.text(key), readOnly: true, plain: true, verbatim: true, value: String(value)});
        }
        addInfo('Version', metadata.version);
        addInfo('Vendor', metadata.vendor);
        addInfo('App ID', id);
        if (Number(metadata.appsize) > 0) addInfo('App Size', maintenance.size(Number(metadata.appsize)));
        return { title: Ui.appName(app), appArtwork: app, hideNotes: !!app.systemEntry, rows: rows };
    }

    function choicePage(owner, order) {
        return { title: owner.label, illustration: owner.illustration, twoLineRows: !!owner.formatDetail, rows: (order || owner.choices).map(function (v) {
            return { label: owner.format ? owner.format(v) : Ui.text(String(v)),
                     note: owner.choiceNote ? owner.choiceNote(v) : '',
                     detail: owner.formatDetail ? owner.formatDetail(v) : '', checked: v === owner.current,
                     imageMask: owner.choiceImage ? owner.choiceImage(v) : '',
                     symbol: owner.choiceSymbol ? owner.choiceSymbol(v) : '',
                     colorChip: owner.choiceColor ? owner.choiceColor(v) : '', largeChip: !!owner.largeChip,
                     pick: function () { owner.choose(v); } };
        }) };
    }
}
