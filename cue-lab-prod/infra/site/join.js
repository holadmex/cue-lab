// Shows the invite code from the link. Only an 8-character code (A-Z, 2-9, no
// O/I/0/1) is accepted; anything else is ignored. Text only, never HTML.
(function(){
  var m=location.pathname.match(/^\/j\/([A-HJ-NP-Z2-9]{8})\/?$/i);
  if(!m)return;
  var c=m[1].toUpperCase();
  document.getElementById('code').textContent=c.slice(0,4)+' '+c.slice(4);
  document.getElementById('open').href='https://cuelab.holadmex.online/j/'+c;
})();
