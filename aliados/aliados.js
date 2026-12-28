// Portal de aliados · utilidades compartidas. No usa el login de Microsoft:
// el acceso es por código de empresa y la sesión es un token propio guardado en este navegador.
(function(){
  var KEY='pemAliadoToken';
  function esc(t){return String(t==null?'':t).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');}
  window.ALI={
    esc:esc,
    token:function(){try{return localStorage.getItem(KEY)||'';}catch(e){return '';}},
    setToken:function(t){try{localStorage.setItem(KEY,t);}catch(e){}},
    clear:function(){try{localStorage.removeItem(KEY);}catch(e){}},
    qs:function(n){return new URLSearchParams(location.search).get(n)||'';},
    fecha:function(iso){if(!iso)return '';return new Date(iso).toLocaleDateString('es-MX',{day:'numeric',month:'long',year:'numeric'});},
    // llama a una función de la base de datos; devuelve el objeto o lanza Error con el código
    rpc:async function(fn,args){
      var r=await window.PEM_SB.rpc(fn,args||{});
      if(r.error) throw new Error(r.error.message||'Error de red');
      if(r.data&&r.data.error){var e=new Error(r.data.error);e.code=r.data.error;throw e;}
      return r.data;
    },
    // exige sesión; si no hay (o venció) manda a la entrada
    need:function(){if(!ALI.token()){location.replace('index.html');return false;}return true;},
    top:function(right){
      return '<header class="top"><div class="brand"><div class="k">Production Enhancement México</div><div class="n">PEM Academia · Portal de aliados</div></div><div class="who">'+(right||'')+'</div></header>';
    }
  };
})();
