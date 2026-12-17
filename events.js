// Guest instrumentation for the PUBLIC 0.2.235 helper, disposable VM only.
// Does the app-list subscription reach a developer JS service? No removal calls.
S.register('observe', function (msg) {
    S.call('luna://com.palm.activitymanager/create', {
        start: true, replace: true,
        activity: {
            name: 'beanjar-app-events', description: 'BeanJar app list subscription probe',
            type: {foreground: true, persist: true},
            trigger: {method:'luna://com.webos.applicationManager/dev/listApps',params:{subscribe:true},key:'change'},
            callback: {method:'luna://' + ID + '/observed',params:{}}
        }
    }, function (response) { msg.respond(response.payload); });
});
S.register('observed', function (msg) {
    var a = msg.payload.$activity || {}, event = a.trigger || {};
    S.call('luna://com.palm.db/put', {objects:[{_kind:AKIND,k:'probe',change:event.change||'other',appId:(event.app||{}).id||'none'}]}, function (r) {
        msg.respond(r.payload);
    });
});
S.register('inspect', function (msg) {
    S.call('luna://com.palm.db/find',{query:{from:MKIND}},function (marker) {
        S.call('luna://com.palm.db/find',{query:{from:AKIND}},function (saved) {
            installedApps(function (ids) {
                msg.respond({returnValue:true,marker:marker.payload,state:saved.payload,manager:ids && ids.indexOf(MANAGER)>=0,helper:ids && ids.indexOf(SELF_APP)>=0});
            });
        });
    });
});
