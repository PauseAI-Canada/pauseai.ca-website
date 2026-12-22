// Progressive enhancement for a standard HTML video. All times are in seconds.
const icons = {
  play: '<path d="m8 4 12 8-12 8z"/>', pause: '<path d="M8 5v14m8-14v14" stroke-width="3"/>',
  back: '<path d="M4 10a8.5 8.5 0 1 1 1 7M4 4v6h6"/>',
  forward: '<path d="M20 10a8.5 8.5 0 1 0-1 7m1-13v6h-6"/>',
  full: '<path d="M3 9V3h6m6 0h6v6m0 6v6h-6m-6 0H3v-6"/>',
  exit: '<path d="M9 3v6H3m12-6v6h6m0 6h-6v6m-6 0v-6H3"/>',
  sound: '<path d="m3 10 4 0 5-5v14l-5-5H3zm13-2q4 4 0 8m3-11q6 7 0 14"/>',
  mute: '<path d="m3 10 4 0 5-5v14l-5-5H3zm13 0 6 6m0-6-6 6"/>',
  captions: '<rect x="2" y="5" width="20" height="14" rx="3"/><path d="M10 10q-5-2-5 2t5 2m9-4q-5-2-5 2t5 2"/>'
};
const clock = value => {
  const t = Math.floor(Number.isFinite(value) ? value : 0);
  return (t>=3600 ? Math.floor(t/3600)+':' : '') +
    String(Math.floor(t/60)%60).padStart(t>=3600?2:1,'0')+':'+String(t%60).padStart(2,'0');
};
function mount(root) {
  const labels = JSON.parse(root.dataset.labels);
  const video = root.querySelector('video');
  if (!video || root.querySelector('.rv-bar')) return;
  const view = root.querySelector('[data-view]'), chapter = root.querySelector('[data-chapter]');
  const fallback = video.getAttribute('src') || video.querySelector('source')?.src;
  const bar = document.createElement('div'); bar.className='rv-bar'; video.after(bar);
  const error = document.createElement('div'); error.className='rv-error'; error.setAttribute('role','status'); root.append(error);
  const icon = (button,name,label) => {
    button.setAttribute('aria-label',labels[name]); button.title=labels[name];
    const five = ['back','forward'].includes(name) ? '<text x="12" y="15.5" text-anchor="middle" fill="currentColor" stroke="none" font-size="9" font-family="system-ui">5</text>' : '';
    button.innerHTML='<svg aria-hidden="true" viewBox="0 0 24 24">'+icons[name]+five+'</svg>';
  };
  const button = (name,label,action) => {
    const el=document.createElement('button'); el.type='button'; icon(el,name,label);
    el.addEventListener('click',action); bar.append(el); return el;
  };
  const play = () => video.play().catch(e=>{if(e.name!=='AbortError') error.textContent=labels.retry;});
  const toggle = () => video.paused ? play() : video.pause();
  const seek = time => {if(Number.isFinite(video.duration)) video.currentTime=Math.min(video.duration,Math.max(0,time));};
  const start=button('play','Play',toggle);
  button('back','Rewind 5 seconds',()=>seek(video.currentTime-5));
  button('forward','Forward 5 seconds',()=>seek(video.currentTime+5));
  const slider=document.createElement('input'); slider.type='range'; slider.min=0; slider.max=0;
  slider.step='0.1'; slider.value=0; slider.setAttribute('aria-label',labels.seek); bar.append(slider);
  slider.addEventListener('input',()=>seek(+slider.value));
  const time=document.createElement('span'); time.className='rv-time'; bar.append(time);
  const sound=root.hasAttribute('data-silent') ? null : button('sound','Mute',()=>{video.muted=!video.muted;});
  if(video.querySelector('track[kind="captions"],track[kind="subtitles"]')) {
    const cc=button('captions','Captions',()=>{
      const track=Array.from(video.textTracks).find(t=>['captions','subtitles'].includes(t.kind));
      if(track){track.mode=track.mode==='showing'?'hidden':'showing';cc.setAttribute('aria-pressed',String(track.mode==='showing'));}
    });
    cc.setAttribute('aria-pressed',String(Array.from(video.textTracks).some(t=>t.mode==='showing')));
  }
  // Some phone browsers support full screen only for the native video element.
  // Keep the transport and view selector reachable in an expanded inline player there.
  const full=button('full','Full screen',async()=>{
    if(document.fullscreenElement===root)await document.exitFullscreen();
    else if(root.classList.contains('rv-expanded'))root.classList.remove('rv-expanded');
    else if(document.fullscreenEnabled && root.requestFullscreen){
      try{await root.requestFullscreen();}catch{root.classList.add('rv-expanded');}
    }else root.classList.add('rv-expanded');
    syncFull();
  });
  function syncFull(){
    const expanded=document.fullscreenElement===root||root.classList.contains('rv-expanded');
    icon(full,expanded?'exit':'full',expanded?'Exit full screen':'Full screen');
  }
  document.addEventListener('fullscreenchange',syncFull);
  root.addEventListener('keydown',e=>{if(e.key==='Escape'){root.classList.remove('rv-expanded');syncFull();}});
  for(const [event,name,label] of [['play','pause','Pause'],['pause','play','Play'],['ended','play','Play']])
    video.addEventListener(event,()=>icon(start,name,label));
  video.addEventListener('volumechange',()=>{if(sound)icon(sound,video.muted?'mute':'sound',video.muted?'Unmute':'Mute');});
  function update(){
    slider.max=Number.isFinite(video.duration)?video.duration:0; slider.value=video.currentTime;
    slider.setAttribute('aria-valuetext',clock(video.currentTime));time.textContent=clock(video.currentTime)+' / '+clock(video.duration);
    if(chapter){const active=[...chapter.options].filter(o=>o.value!=='' && +o.value<=video.currentTime).at(-1);chapter.value=active?.value??'';}
  }
  for(const event of ['loadedmetadata','timeupdate','seeked','durationchange'])video.addEventListener(event,update);
  root.tabIndex=0;
  root.addEventListener('keydown',e=>{
    if(e.altKey||e.metaKey||e.ctrlKey||e.target.closest('select')||!['ArrowLeft','ArrowRight',' '].includes(e.key))return;
    if(e.key===' ' && e.target.closest('button,input'))return;
    e.preventDefault(); if(e.key===' ')toggle();else seek(video.currentTime+(e.key==='ArrowLeft'?-5:5));
  });
  video.addEventListener('click',toggle);
  chapter?.addEventListener('change',()=>{if(chapter.value!=='')seek(+chapter.value);});
  let generation=0,objectUrl,controller;
  async function load(src,position=0,resume=false) {
    if(!src)return;
    const current=++generation;controller?.abort();controller=new AbortController();
    video.pause();error.textContent='';let next=src;
    if(root.hasAttribute('data-buffer')){
      try{const response=await fetch(src,{signal:controller.signal});if(!response.ok)throw Error(response.status);next=URL.createObjectURL(await response.blob());}
      catch(e){if(e.name==='AbortError')return;}
    }
    if(current!==generation){if(next.startsWith('blob:'))URL.revokeObjectURL(next);return;}
    const previous=objectUrl;objectUrl=next.startsWith('blob:')?next:null;
    video.preload='auto';
    video.addEventListener('loadeddata',()=>{if(current===generation){if(position>0)seek(position);if(resume)play();}},{once:true});
    video.src=next;
    if(previous)video.addEventListener('loadeddata',()=>URL.revokeObjectURL(previous),{once:true});
  }
  view?.addEventListener('change',()=>load(view.value,video.currentTime,!video.paused));
  video.addEventListener('error',()=>{error.textContent=labels.error;});
  const poster = root.querySelector('.guide-play');
  poster.hidden=false;
  poster.addEventListener('click',play);
  video.addEventListener('play',()=>{poster.hidden=true;});
  video.addEventListener('seeked',()=>{poster.hidden=true;});
  video.addEventListener('ended',()=>{poster.hidden=false;});
  video.controls=false;update();
  if(root.hasAttribute('data-buffer')||view)load(view?.value||fallback);
}
document.querySelectorAll('[data-review-player]').forEach(mount);
