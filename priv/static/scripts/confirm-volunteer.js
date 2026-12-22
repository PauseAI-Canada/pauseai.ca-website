// The server includes this only for user-activated volunteer links.
// Keep a normal form available if the browser blocks scripts.
if (window.top === window && !document.prerendering) {
  document.getElementById("participation-confirm").form.requestSubmit()
}
