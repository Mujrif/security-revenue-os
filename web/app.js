const chat = document.getElementById("chat");
const messagesEl = document.getElementById("messages");
const welcome = document.getElementById("welcome");
const composer = document.getElementById("composer");
const promptEl = document.getElementById("prompt");
const sendButton = document.getElementById("sendButton");
const historyEl = document.getElementById("history");

let sessionId = crypto.randomUUID();
let messages = [];

function escapeHtml(text){
  return text
    .replaceAll("&","&amp;")
    .replaceAll("<","&lt;")
    .replaceAll(">","&gt;");
}

function formatText(text){
  return escapeHtml(text)
    .replace(/\*\*(.*?)\*\*/g,"<strong>$1</strong>")
    .replace(/\n/g,"<br>");
}

function render(){
  welcome.style.display = messages.length ? "none" : "block";

  messagesEl.innerHTML = messages.map(m => `
    <div class="message ${m.role}">
      ${
        m.role === "user"
        ? `<div class="bubble">${formatText(m.content)}</div>`
        : `<div><div class="label">Commander</div>${formatText(m.content)}</div>`
      }
    </div>
  `).join("");

  chat.scrollTop = chat.scrollHeight;
}

function saveConversation(){
  if(!messages.length) return;

  const history = JSON.parse(
    localStorage.getItem("stm-chat-history") || "[]"
  );

  const title = messages[0]?.content?.slice(0,55) || "New conversation";

  const existing = history.findIndex(x => x.id === sessionId);

  const item = {
    id: sessionId,
    title,
    messages,
    updatedAt: Date.now()
  };

  if(existing >= 0) history[existing] = item;
  else history.unshift(item);

  localStorage.setItem(
    "stm-chat-history",
    JSON.stringify(history.slice(0,25))
  );

  renderHistory();
}

function renderHistory(){
  const history = JSON.parse(
    localStorage.getItem("stm-chat-history") || "[]"
  );

  historyEl.innerHTML = history.map(x => `
    <button class="history-item" data-id="${x.id}">
      ${escapeHtml(x.title)}
    </button>
  `).join("");
}

async function send(text){
  if(!text.trim()) return;

  messages.push({
    role:"user",
    content:text.trim()
  });

  render();

  promptEl.value = "";
  sendButton.disabled = true;

  const typing = document.createElement("div");
  typing.className = "message assistant typing";
  typing.innerHTML = "<div><div class='label'>Commander</div>Working…</div>";

  messagesEl.appendChild(typing);
  chat.scrollTop = chat.scrollHeight;

  try{
    const res = await fetch("/api/chat",{
      method:"POST",
      headers:{
        "Content-Type":"application/json"
      },
      body:JSON.stringify({
        session_id:sessionId,
        messages
      })
    });

    const data = await res.json();

    typing.remove();

    if(!res.ok){
      throw new Error(data.detail || "Request failed");
    }

    messages.push({
      role:"assistant",
      content:data.message
    });

    sessionId = data.session_id;

    saveConversation();
    render();

  }catch(err){
    typing.remove();

    messages.push({
      role:"assistant",
      content:"I couldn't complete that request. " + err.message
    });

    render();
  }

  sendButton.disabled = false;
  promptEl.focus();
}

composer.addEventListener("submit",e=>{
  e.preventDefault();
  send(promptEl.value);
});

document.querySelectorAll(".suggestions button").forEach(btn=>{
  btn.addEventListener("click",()=>{
    send(btn.textContent);
  });
});

document.getElementById("newChat").addEventListener("click",()=>{
  sessionId = crypto.randomUUID();
  messages = [];
  render();
});

historyEl.addEventListener("click",e=>{
  const btn = e.target.closest(".history-item");
  if(!btn) return;

  const history = JSON.parse(
    localStorage.getItem("stm-chat-history") || "[]"
  );

  const item = history.find(x => x.id === btn.dataset.id);

  if(item){
    sessionId = item.id;
    messages = item.messages || [];
    render();
  }
});

document.getElementById("menuButton").addEventListener("click",()=>{
  document.getElementById("sidebar").classList.toggle("open");
});

promptEl.addEventListener("input",()=>{
  promptEl.style.height = "auto";
  promptEl.style.height =
    Math.min(promptEl.scrollHeight,170) + "px";
});

renderHistory();
render();
