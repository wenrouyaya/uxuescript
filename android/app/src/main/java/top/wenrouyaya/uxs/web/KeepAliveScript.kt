package top.wenrouyaya.uxs.web

/**
 * Silent in-page audio keep-alive (like the iOS PageKeepAlive's muted AudioContext), sent with
 * evaluateJavascript into the main frame only — the injected scripts are not touched. A page that
 * plays audio is exempt from Chromium's strongest background throttling. The oscillator runs at
 * 40 Hz with gain 0.0001 (inaudible). Idempotent, and every failure is swallowed so the course page
 * can never break: it returns a short state string for the log.
 */
object KeepAliveScript {
    private const val SOURCE = """(function(on){try{
var w=window,k=w.__uxsKeepAlive||(w.__uxsKeepAlive={});
if(on){
if(!k.ctx){var C=w.AudioContext||w.webkitAudioContext;if(!C)return 'unsupported';
var c=new C(),o=c.createOscillator(),g=c.createGain();
g.gain.value=0.0001;o.frequency.value=40;o.connect(g);g.connect(c.destination);o.start();k.ctx=c;
if(!k.vis){k.vis=function(){try{if(k.ctx&&k.ctx.state!=='running')k.ctx.resume().catch(function(){});}catch(e){}};
document.addEventListener('visibilitychange',k.vis);}}
if(k.ctx.state!=='running'){k.ctx.resume().catch(function(){});}
return 'on:'+k.ctx.state;}
if(k.ctx){var x=k.ctx;k.ctx=null;try{x.close().catch(function(){});}catch(e){}}
return 'off';
}catch(e){return 'error:'+(e&&e.name||e);}})"""

    fun command(on: Boolean): String = "$SOURCE($on)"
}
