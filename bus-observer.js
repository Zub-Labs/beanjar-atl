// Instrument a release JS service inside a throwaway guest. Keep a referenced
// deadline for every DB request and activity create/cancel. Only log latencies.
(function (service) {
    var original = service.call;
    service.call = function (method, body, reply) {
        if (!/palm\.db\/|activitymanager\/(create|cancel)$/.test(method))
            return original.apply(this, arguments);
        var start = Date.now();
        var deadline = setTimeout(function () {console.log("BJ timeout " + method);}, 30000);
        return original.call(this, method, body, function (event) {
            clearTimeout(deadline);
            console.log("BJ latency " + method + " " + (Date.now() - start));
            reply(event);
        });
    };
}(S));
