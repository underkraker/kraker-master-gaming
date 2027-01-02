"use strict";
const $ = (id) => document.getElementById(id);
const val = (v) => v === null || v === undefined ? "—" : String(v);
const text = (id, value) => { $(id).textContent = val(value); };
let currentProbe = null, running = false, fetching = false;
function note(msg, error=false) { const n=$("notice");n.textContent=msg;n.className=error?"notice error":"notice"; }
function el(tag, cls, label) { const n=document.createElement(tag); if(cls)n.className=cls;if(label!==undefined)n.textContent=label;return n; }
function pill(state) {
  const labels={active:["Activo","ok"],inactive:["Inactivo","warn"],failed:["Fallo","bad"],unknown:["No registrado",""],unverified:["Sin verificar",""],activating:["Iniciando","warn"],deactivating:["Deteniendo","warn"],reloading:["Recargando","warn"]};
  const [label, cls]=labels[state]||["Sin verificar",""];
  return el("span","badge "+cls,label);
}
function renderProbe(p) {
  currentProbe=p;
  const rows=$("probe-rows");rows.replaceChildren();
  if(!p){text("latency","—");text("latency-note","Sin prueba web");text("probe-result","Sin prueba ejecutada desde este panel.");return;}
  const ms=p.mean_us===null?"Sin respuesta":(p.mean_us/1000).toFixed(3)+" ms";
  text("latency",ms);text("latency-note",new Date(p.timestamp*1000).toLocaleString());
  text("probe-result",p.received+"/"+p.attempts+" rondas recibidas · "+ms);
  for(const row of p.ports){
    const line=el("div","probe-row");
    line.append(el("strong","",String(row.port)),el("span","",row.received+"/5 · jitter "+(row.jitter_us===null?"—":(row.jitter_us/1000).toFixed(3)+" ms")),el("span","",row.mean_us===null?"Sin respuesta":(row.mean_us/1000).toFixed(3)+" ms"));
    rows.append(line);
  }
}
function render(s) {
  text("machine",[s.os,s.hostname].filter(Boolean).join(" · "));
  text("access-mode",s.access_mode||"Acceso restringido");
  text("ram",s.memory_percent===null?"—":s.memory_percent+"%");
  $("ram-bar").style.width=Math.max(0,Math.min(100,s.memory_percent||0))+"%";
  text("load",s.load_1m);
  text("uptime",s.uptime_seconds===null?"—":"Activo "+Math.floor(s.uptime_seconds/86400)+" d "+Math.floor((s.uptime_seconds%86400)/3600)+" h");
  text("users",s.registered_users);text("bbr",s.congestion);text("qdisc",s.qdisc);text("blood",s.blood?"Disponible":"No instalado");
  const services=$("services");services.replaceChildren();
  for(const svc of s.services){const row=el("div","service-row");row.append(el("span","",svc.name),pill(svc.state));services.append(row);}
  const ports=$("ports");ports.replaceChildren();
  for(const p of s.ports){const card=el("div","port");card.append(el("strong","",String(p.port)),el("span","badge "+(p.listening===true?"ok":""),p.listening===true?"Escucha":p.listening===false?"Sin escucha":"Sin verificar"));ports.append(card);}
  if(!running)renderProbe(s.probe);
  text("updated","Actualizado "+new Date(s.timestamp*1000).toLocaleTimeString());
  $("probe").disabled=running||!s.blood;
}
async function refresh() {
  if(fetching)return;fetching=true;$("refresh").disabled=true;
  try{const res=await fetch("/api/status",{cache:"no-store"});if(!res.ok)throw Error();render(await res.json());note("Conectado · datos de la VPS actualizados.");}
  catch{note("No se pudo consultar el servidor. Revisa la conexión de acceso.",true);}
  finally{fetching=false;$("refresh").disabled=false;}
}
async function startProbe() {
  if(running)return;running=true;$("probe").disabled=true;text("probe-result","Ejecutando 15 rondas locales de BadVPN...");
  try{const res=await fetch("/api/probe",{method:"POST",headers:{"X-Kraker-Action":"diagnostic"}});const data=await res.json();if(!res.ok)throw Error(data.error||"Error de prueba");renderProbe(data);}
  catch(e){renderProbe(null);text("probe-result",e.message||"No se pudo completar la prueba.");}
  finally{running=false;$("probe").disabled=false;}
}
$("refresh").addEventListener("click",refresh);
$("probe").addEventListener("click",startProbe);
document.querySelectorAll(".nav-link").forEach(a=>a.addEventListener("click",()=>{document.querySelectorAll(".nav-link").forEach(b=>b.classList.toggle("active",a===b));}));
refresh();setInterval(refresh,12000);

let adminBusy=false;
async function adminRequest(action,fields={},mutate=false,label="") {
  if(adminBusy){text("admin-status","Hay una operación en curso. Espera a que termine.");return null;}
  if(mutate&&!window.confirm("¿Aplicar "+(label||action)+"? Puede modificar tu VPS o desconectar jugadores."))return null;
  adminBusy=true; text("admin-status","Ejecutando "+(label||action)+"…");
  try {
    const res=await fetch("/api/admin",{method:"POST",headers:{"Content-Type":"application/json","X-Kraker-Action":"admin"},body:JSON.stringify({action,...fields,...(mutate?{confirm:"APLICAR"}:{})})});
    const data=await res.json();
    if(!res.ok||!data.ok){text("admin-status","Operación no completada");text("admin-output",data.message||"Error de administración");return null;}
    text("admin-status","Operación completada");text("admin-output",data.message||"Consulta completada.");
    return data;
  } catch(e){text("admin-status","No se pudo confirmar el resultado. Comprueba el estado antes de repetir.");return null;}
  finally{adminBusy=false;refresh();}
}
async function listUsers(){
  const data=await adminRequest("users.list");
  if(!data)return;
  const list=$("user-list");list.replaceChildren();
  for(const u of data.users){
    const row=el("div","user-row"), details=el("div");
    details.append(el("strong","",u.name),el("small","", "Vence: "+u.expires+" · TTY "+u.tty));
    const btn=el("button","secondary danger",u.managed?"Eliminar":"Legado / protegido");btn.disabled=!u.managed;
    btn.addEventListener("click",async()=>{if(await adminRequest("users.delete",{name:u.name},true,"eliminar "+u.name))listUsers();});
    row.append(details,btn);list.append(row);
  }
  if(!data.users.length)list.append(el("p","foot","Sin usuarios registrados."));
}
$("list-users").addEventListener("click",listUsers);
$("user-form").addEventListener("submit",async e=>{
  e.preventDefault();const pass=$("user-password");
  const credential=$("new-credential");credential.hidden=true;credential.textContent="";
  const data=await adminRequest("users.create",{name:$("user-name").value,days:Number($("user-days").value),tty:Number($("user-tty").value),password:pass.value},true,"crear cuenta Linux con acceso SSH");
  pass.value="";
  if(data){credential.hidden=false;credential.textContent="Usuario: "+data.user+"\nContraseña (solo esta vez): "+data.password+"\nVence: "+data.expires;await listUsers();}
});
$("port-form").addEventListener("submit",async e=>{e.preventDefault();await adminRequest("ports.allow",{port:Number($("port-number").value),protocol:$("port-proto").value,source:$("port-source").value},true,"abrir puerto para el origen indicado");});
document.querySelectorAll("[data-action]").forEach(button=>button.addEventListener("click",()=>adminRequest(button.dataset.action,{},button.dataset.read!=="true",button.textContent)));
document.querySelectorAll("[data-service]").forEach(button=>button.addEventListener("click",()=>adminRequest("service."+button.dataset.service,{unit:$("service-unit").value},button.dataset.service!=="logs",button.textContent+" "+$("service-unit").value)));
