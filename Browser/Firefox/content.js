/* Only reads playback metadata on the two declared YouTube hosts. */
function snapshot() {
  const video = document.querySelector('video');
  const id = new URL(location.href).searchParams.get('v');
  if (!video || !id || !/^[\w-]{11}$/.test(id)) return null;
  const music = location.hostname === 'music.youtube.com';
  return {id, title: (document.querySelector(music ? 'ytmusic-player-bar .title' : 'ytd-watch-metadata h1')?.textContent || document.title.replace(/ - YouTube$/, '')).trim().slice(0, 500),
    artist: (document.querySelector(music ? 'ytmusic-player-bar .byline' : 'ytd-watch-metadata #channel-name')?.textContent || '').trim().slice(0, 500),
    playing: !video.paused && !video.ended, position: video.currentTime || 0,
    duration: Number.isFinite(video.duration) ? video.duration : 0, music};
}
function publish() { browser.runtime.sendMessage({type: 'state', state: snapshot()}).catch(() => {}); }
for (const event of ['play', 'pause', 'seeked', 'ended', 'loadedmetadata', 'yt-navigate-finish']) document.addEventListener(event, publish, true);
setInterval(publish, 1000);
publish();
browser.runtime.onMessage.addListener(async message => {
  const state = snapshot();
  if (!state || message.id !== state.id) return;
  const video = document.querySelector('video');
  switch (message.action) {
    case 'toggle': if (video.paused) await video.play(); else video.pause(); break;
    case 'seek': if (Number.isFinite(message.position) && state.duration > 0) video.currentTime = Math.max(0, Math.min(state.duration, message.position)); break;
    case 'next': document.querySelector(state.music ? 'ytmusic-player-bar .next-button' : '.ytp-next-button')?.click(); break;
    case 'previous': document.querySelector(state.music ? 'ytmusic-player-bar .previous-button' : '.ytp-prev-button')?.click(); break;
  }
  publish();
});
