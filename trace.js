// Observe the guest's public helper without changing callback order or timeout policy.
process.on('uncaughtException',function(e){ console.log('BJ exception '+String(e.stack||e).replace(/\n/g,' ')); process.exit(1); });
process.on('exit',function(code){console.log('BJ exit '+code);});
var call0=S.call;
S.call=function(uri,params,cb){
 console.log('BJ call '+uri);
 return call0.call(S,uri,params,function(r){
   console.log('BJ reply '+uri+' '+JSON.stringify(r.payload).slice(0,160));
   cb(r);
 });
};
var pub0=lunaPub;
lunaPub=function(uri,p,ms,cb){
 console.log('BJ pub '+uri);
 pub0(uri,p,ms,function(e,out){
   console.log('BJ done '+uri+' '+String(e)+' size='+out.length);
   cb(e,out);
 });
};
