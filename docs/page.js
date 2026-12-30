(function(){
  var box=document.getElementById('edith'),bubble=document.getElementById('bubble'),pet=box.querySelector('iframe'),ready=false,timer,tick,audio,still=matchMedia('(prefers-reduced-motion:reduce)').matches;
  function tell(){if(ready)pet.contentWindow.postMessage([].slice.call(arguments),'*')}
  function say(text,secs,lang){clearTimeout(timer);bubble.textContent=text;bubble.lang=lang||'en';bubble.hidden=!text;busy();if(text)timer=setTimeout(function(){bubble.hidden=true;busy();tell('mood','idle')},(secs||4)*1000)}
  var speak=say;
  function busy(){box.classList.toggle('busy',!bubble.hidden||!!audio)} // on a phone she only appears when she has something to say
  function quiet(){clearInterval(tick);if(audio){audio.pause();audio=null}tell('talk',false);tell('feel','calm');document.querySelectorAll('.playing').forEach(function(b){b.classList.remove('playing')});busy()}
  addEventListener('message',function(e){if(e.source!==pet.contentWindow||e.data!=='edith-ready')return;ready=true;tell('mood','wave');say('Hi! I’m Dora.',2);setTimeout(function(){if(!touched&&!away)run('tidy')},2200)});

  // The drawn desktop. Each request is a little play; a new one stops the one before.
  var $=function(q){return document.querySelector(q)},all=function(q){return [].slice.call(document.querySelectorAll(q))};
  var desk=$('#desk'),room=desk.firstElementChild,cursor=$('#cursor'),said=$('#said'),turn=0,touched=false,away=false,files=all('.grid .pdf'),dir=$('.dir');
  var words={tidy:'“Put the PDFs in my Downloads into one folder.”',dark:'“Where do I turn on dark mode?”',cal:'“भोलि के छ?”',ask:'“Clear out my old installers.”'};
  function rest(ms){return new Promise(function(r){setTimeout(r,still?0:ms)})}
  function to(el,x,y){var a=room.getBoundingClientRect(),b=el.getBoundingClientRect();cursor.style.transform='translate('+(b.left-a.left+b.width*(x||.5))+'px,'+(b.top-a.top+b.height*(y||.4))+'px)';return rest(650)}
  var apps={tidy:['Finder','finder'],dark:['System Settings','settings'],cal:['Calendar','calendar'],ask:['Finder','finder']};
  function open(name){var ap=apps[name];if(ap){$('#app').textContent=ap[0];$('.menubar').classList.toggle('long',name==='dark');all('[data-app]').forEach(function(s){var me=s.dataset.app===ap[1];s.classList.toggle('hop',me&&ap[1]!=='finder');if(ap[1]!=='finder'&&me)s.classList.add('run')})}all('.win').forEach(function(w){w.classList.toggle('show',w.dataset.win===name)});all('[data-do]').forEach(function(b){b.classList.toggle('now',b.dataset.do===name)})}
  async function run(name){
    var say=function(t,s,l){if(!away)speak(t,s,l)},me=++turn,gone=function(){return me!==turn};quiet();
    desk.classList.remove('night','ringed','lit','full');$('#count').textContent='7 items';files.forEach(function(f){f.style.transform=f.style.opacity='';f.classList.remove('sel')});dir.dataset.n='';dir.classList.remove('drop');
    said.textContent=words[name];said.lang=name==='cal'?'ne':'en';open(name);
    if(name==='ask'){$('#q').textContent='Move 3 old installers to the Trash?';tell('mood','ask');say('Shall I?',30);return}
    tell('mood',name==='tidy'?'work':'listen');say(name==='cal'?'तपाईंको क्यालेन्डर हेर्दैछु।':name==='dark'?'Finding the switch for you.':'Putting your PDFs together.',2.4,name==='cal'?'ne':'en');await rest(700);if(gone())return;
    if(name==='tidy'){
      for(var n=0;n<files.length;n++){var f=files[n];await to(f,.55,.4);if(gone())return;f.classList.add('sel');await rest(180);if(gone())return;
        var a=f.getBoundingClientRect(),b=dir.getBoundingClientRect();dir.classList.add('drop');
        f.style.transform='translate('+(b.left-a.left)+'px,'+(b.top-a.top)+'px) scale(.5)';f.style.opacity=0;await to(dir);if(gone())return;dir.dataset.n=n+1;$('#count').textContent=(6-n)+' items';dir.classList.remove('drop')}
      tell('mood','done');say('Done. Three PDFs, one folder.',5)}
    if(name==='dark'){await to($('[data-look=dark]'),1.15,.9);if(gone())return;desk.classList.add('ringed');tell('mood','wave');say('Right here. You click it.',30)}
    if(name==='cal'){await to($('.tom'),.75,.93);if(gone())return;desk.classList.add('lit');tell('talk',true);say('भोलि १० बजे डिजाइन मिटिङ छ, अनि ३ बजे डेन्टिस्ट।',7,'ne');await rest(2600);if(!gone())tell('talk',false)}
  }
  all('[data-do]').forEach(function(b){b.onclick=function(){touched=true;run(b.dataset.do)}});
  all('[data-look]').forEach(function(b){b.onclick=function(){touched=true;turn++;quiet();var d=b.dataset.look==='dark';desk.classList.toggle('night',d);desk.classList.remove('ringed');tell('mood','done');say(d?'That’s it. Good night, sun.':'And it’s day again.',4)}});
  all('[data-answer]').forEach(function(b){b.onclick=function(){touched=true;turn++;quiet();var a=b.dataset.answer;
    if(a==='but'){said.textContent='“Yes, but keep Zoom.”';$('#q').textContent='Move 2 old installers to the Trash, and keep Zoom?';tell('mood','ask');say('Okay, I’ll keep Zoom. And the other two?',30);return}
    open('');desk.classList.toggle('full',a==='yes');tell('mood',a==='yes'?'done':'idle');say(a==='yes'?'Done. They’re in the Trash if you change your mind.':'Okay, I left them where they are.',5)}});

  // The drawing: every line is drawn in turn, and it is simply there if nothing moves.
  var art=$('#art'),lines=all('#art .ln path');
  // Her own strokes in her own order. Long shading runs faster than the lines, and all of it takes 16 seconds.
  var part=lines.map(function(p){return 3+Math.sqrt(p.getTotalLength())}),sum=part.reduce(function(a,b){return a+b},0);
  function sketch(){if(still)return;var t=0;lines.forEach(function(p,i){var l=p.getTotalLength(),d=part[i]/sum*16000;p.getAnimations().forEach(function(a){a.cancel()});p.animate([{strokeDasharray:l+' '+l,strokeDashoffset:l,opacity:0},{opacity:1,offset:.02},{strokeDasharray:l+' '+l,strokeDashoffset:0,opacity:1}],{duration:d,delay:t,fill:'backwards'});t+=d})}
  $('#redraw').onclick=function(){sketch();tell('mood','work');say('Watch this.',3)};
  var artSeen=new IntersectionObserver(function(e){if(e[0].isIntersecting){artSeen.disconnect();sketch()}},{threshold:.35});artSeen.observe(art);

  document.querySelectorAll('[data-play]').forEach(function(b){b.onclick=function(){
    var again=b.classList.contains('playing');turn++;quiet();if(again)return;say('');b.classList.add('playing');
    var a=audio=new Audio('voice/'+b.dataset.play+'.m4a');tell('mood','idle');tell('feel',b.dataset.feel);
    a.onplaying=function(){busy();tell('talk',true);tick=setInterval(function(){tell('kick')},210)};
    a.onended=function(){if(audio===a)quiet()};a.onerror=function(){if(audio===a){quiet();say('That sound didn’t load. Try again.')}};
    var p=a.play();if(p)p.catch(function(){if(audio===a)quiet()})}});

  document.querySelectorAll('[data-copy]').forEach(function(b){b.onclick=function(){navigator.clipboard.writeText(b.parentNode.querySelector('code').textContent).then(function(){b.textContent='Copied';setTimeout(function(){b.textContent='Copy'},1800)},function(){b.textContent='Select it to copy'})}});

  new IntersectionObserver(function(e){away=e[0].intersectionRatio<=.45;box.classList.toggle('big',!away);if(away&&!audio){clearTimeout(timer);bubble.hidden=true;busy();tell('mood','idle')}},{threshold:[0,.45,.8]}).observe(document.getElementById('top'));

  if(!still){var wait=false;addEventListener('pointermove',function(e){if(wait)return;wait=true;setTimeout(function(){wait=false},60);var r=box.getBoundingClientRect();tell('look',Math.max(-1,Math.min(1,(e.clientX-(r.left+r.width/2))/500)),Math.max(-1,Math.min(1,((r.top+r.height/2)-e.clientY)/400)))},{passive:true})}
})();
