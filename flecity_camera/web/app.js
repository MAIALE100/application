(() => {
  const root = document.getElementById('camera');
  const panel = document.getElementById('panel');
  const album = document.getElementById('album');
  const toast = document.getElementById('toast');
  const gallery = new window.CameraGallery();
  const viewer = document.getElementById('photo-viewer');
  const deleteDialog = document.getElementById('delete-confirm');
  let deleteId=null;
  const fields = [...document.querySelectorAll('[data-setting]')];
  const defaults = {fov:55,focus:5,focusWidth:2,blur:0,exposure:0,saturation:1,warmth:0,filter:'natural'};
  const errors = {
    CAMERA_BUSY:'ほかのカメラが使用中です。', CAMERA_CLOSED:'カメラが閉じています。',
    CAPTURE_BUSY:'撮影の準備中です。少しお待ちください。',
    SCREENSHOT_UNAVAILABLE:'撮影には screenshot-basic の起動が必要です。',
    CAPTURE_TIMEOUT:'撮影がタイムアウトしました。もう一度お試しください。',
    OVERLAY_TIMEOUT:'撮影画面の準備ができませんでした。もう一度お試しください。',
    CAPTURE_FAILED:'撮影できませんでした。', INVALID_PHOTO:'写真の形式またはサイズを確認できませんでした。',
    NO_FOCUS_TARGET:'中央の被写体にピントを合わせられませんでした。',
    INVALID_SETTINGS:'設定値を確認してください。', INVALID_FILTER:'フィルターを確認してください。'
  };
  let active=false, editing=false, capturing=false, settings={...defaults}, pending={}, flight={}, sending=null, generation=0, timer, toastTimer;
  const resource = typeof GetParentResourceName === 'function' ? GetParentResourceName() : null;
  async function api(action, data={}) {
    if (!resource) return {ok:false,error:'CAMERA_CLOSED'};
    const response = await fetch('https://'+resource+'/'+action, {
      method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(data)
    });
    if (!response.ok) throw new Error('通信できませんでした。');
    return response.json();
  }
  function say(message) {
    toast.textContent=message; toast.hidden=false;
    clearTimeout(toastTimer); toastTimer=setTimeout(()=>{toast.hidden=true;},4500);
  }
  function fail(code) { say(errors[code] || '操作できませんでした。もう一度お試しください。'); }
  async function action(name, data) {
    try { const result=await api(name,data); if (!result.ok) fail(result.error); return result; }
    catch { say('カメラと通信できませんでした。'); return {ok:false}; }
  }
  function format(key, value) {
    if (key==='fov') return Math.round(value)+'°';
    if (key==='focus'||key==='focusWidth') return value.toFixed(1)+' m';
    if (key==='exposure') return (value>0?'+':'')+value.toFixed(2);
    if (key==='warmth') return value===0?'ニュートラル':(value>0?'暖色 ':'寒色 ')+Math.round(Math.abs(value)*100);
    return Math.round(value*100)+'%';
  }
  function render() {
    panel.hidden=!editing;
    for (const input of fields) {
      const key=input.dataset.setting;
      input.value=settings[key];
      document.getElementById(key+'-value').textContent=format(key,settings[key]);
    }
    for (const button of document.querySelectorAll('[data-filter]')) {
      button.setAttribute('aria-pressed',String(button.dataset.filter===settings.filter));
    }
    document.getElementById('lens-info').textContent=format('fov',settings.fov);
    document.getElementById('focus-info').textContent='MF '+format('focus',settings.focus);
    document.getElementById('look-info').textContent=settings.filter.toUpperCase();
    document.getElementById('shutter').disabled=capturing;
  }
  async function flush() {
    clearTimeout(timer);
    if (sending) {await sending; return flush();}
    if (!Object.keys(pending).length) return;
    flight=pending; pending={};
    const version=generation;
    sending=action('update',flight);
    const result=await sending;
    flight={}; sending=null;
    if (result.settings && active && version===generation) {settings={...result.settings,...pending}; render();}
    if (Object.keys(pending).length) await flush();
  }
  for (const input of fields) input.addEventListener('input',()=>{
    const key=input.dataset.setting, value=Number(input.value);
    settings[key]=value; pending[key]=value; render();
    clearTimeout(timer); timer=setTimeout(flush,60);
  });
  for (const button of document.querySelectorAll('[data-filter]')) button.addEventListener('click',async()=>{
    pending.filter=button.dataset.filter;
    await flush();
  });
  async function loadAlbum() {
    try {
      const photos=await gallery.list();
      document.getElementById('photo-count').textContent=photos.length;
      const container=document.getElementById('photos'); container.replaceChildren();
      if (!photos.length) {const p=document.createElement('p');p.className='note';p.textContent='まだ写真がありません。好きな景色を一枚、撮ってみましょう。';container.append(p);}
      for (const photo of photos) {
        const figure=document.createElement('figure'), image=document.createElement('img'), open=document.createElement('button');
        image.src=photo.image; image.alt='撮影した街の写真'; image.loading='lazy';
        open.className='photo-open';open.setAttribute('aria-label','写真を大きく表示');
        open.append(image);open.addEventListener('click',()=>{
          document.getElementById('full-photo').src=photo.image;viewer.showModal();
        });
        const caption=document.createElement('figcaption'), date=document.createElement('span'), remove=document.createElement('button');
        date.textContent=new Date(photo.createdAt).toLocaleString('ja-JP');
        remove.textContent='削除'; remove.setAttribute('aria-label',date.textContent+' の写真を削除');
        remove.addEventListener('click',()=>{
          deleteId=photo.id;deleteDialog.showModal();document.getElementById('delete-cancel').focus();
        });
        caption.append(date,remove);figure.append(open,caption);container.append(figure);
      }
    } catch {say('この端末のアルバムを開けません。保存領域の設定を確認してください。');}
  }
  document.getElementById('close').onclick=()=>action('close');
  document.getElementById('settings').onclick=()=>action('edit');
  document.getElementById('resume').onclick=async()=>{await flush();album.hidden=true;await action('edit');};
  document.getElementById('reset').onclick=async()=>{pending={...defaults};await flush();};
  document.getElementById('focus-target').onclick=async()=>{await flush();await action('focus');};
  document.getElementById('shutter').onclick=async()=>{
    if (capturing) return;
    await flush(); await action('capture');
  };
  document.getElementById('album-toggle').onclick=async()=>{
    if (!editing) await action('edit');
    album.hidden=false; await loadAlbum();document.getElementById('album-close').focus();
  };
  document.getElementById('album-close').onclick=()=>{album.hidden=true;document.getElementById('album-toggle').focus();};
  document.getElementById('viewer-close').onclick=()=>viewer.close();
  document.getElementById('delete-cancel').onclick=()=>{deleteId=null;deleteDialog.close();};
  document.getElementById('delete-yes').onclick=async()=>{
    const id=deleteId;deleteId=null;deleteDialog.close();
    if (!id) return;
    try {await gallery.remove(id);await loadAlbum();}
    catch {say('写真を削除できませんでした。');}
  };
  document.addEventListener('keydown',e=>{
    if (!active || capturing) return;
    if (e.key==='Escape' && deleteDialog.open) {e.preventDefault();deleteId=null;deleteDialog.close();}
    else if (e.key==='Escape' && viewer.open) {e.preventDefault();viewer.close();}
    else if (e.key==='Escape') {e.preventDefault();action('close');}
    else if (e.key==='Tab') {
      // Native keypresses only reach NUI in editing mode; keep normal keyboard
      // tab navigation. Use the visible "構図に戻る" button to leave settings.
      if (!editing) e.preventDefault();
    }
  });
  window.addEventListener('message',async event=>{
    const {action:name,data={}}=event.data||{};
    if (name==='open') {generation++;active=true;root.hidden=false;await loadAlbum();}
    else if (name==='close') {
      generation++;active=false;editing=false;capturing=false;root.hidden=true;album.hidden=true;
      viewer.close();deleteDialog.close();deleteId=null;document.getElementById('full-photo').removeAttribute('src');
      document.body.classList.remove('capturing');pending={};flight={};clearTimeout(timer);
    } else if (name==='state') {
      const wasEditing=editing;
      settings={...data.settings,...flight,...pending};editing=!!data.editing;capturing=!!data.capturing;render();
      if (editing && !wasEditing) document.getElementById('fov').focus();
      document.getElementById('shutter').title=data.screenshot?'撮影':'screenshot-basic の起動が必要です';
    } else if (name==='captureStart') {
      capturing=true;document.body.classList.add('capturing');
      requestAnimationFrame(()=>requestAnimationFrame(()=>action('overlayHidden',{id:data.id})));
    } else if (name==='captureEnd') {capturing=false;document.body.classList.remove('capturing');render();}
    else if (name==='error') fail(data.code);
    else if (name==='photo' && active) {
      try {await gallery.add(data.image,data.settings);await loadAlbum();say('この端末のアルバムに保存しました。');}
      catch {say('写真を保存できませんでした。端末の空き容量や保存設定を確認してください。');}
    }
  });
  action('ready');
})();
