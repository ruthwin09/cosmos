if (/^\/(admin|delivery)\/?$/.test(location.pathname)) {
  document.title='COSMOS · Staff portal'
  void import('./main')
} else {
  void import('./shop')
  if('serviceWorker' in navigator) window.addEventListener('load',()=>navigator.serviceWorker.register('/sw.js').catch(()=>{}))
}
