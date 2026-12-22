"use strict";
const TESTER_API = "https://saltwater-testers-api.onrender.com";
let testerCredential = null;
let testerName = null;

const byId = id => document.getElementById(id);
const setStatus = (id, message) => { byId(id).textContent = message; };
async function request(path, options = {}) {
  const headers = { "Accept":"application/json", ...(options.headers || {}) };
  if (options.body) headers["Content-Type"] = "application/json";
  if (testerCredential) headers.Authorization = "Bearer " + testerCredential;
  const response = await fetch(TESTER_API + path, { ...options, headers, cache:"no-store" });
  let data = {};
  try { data = await response.json(); } catch (_) {}
  if (!response.ok) throw new Error(data.detail || "Tester service request failed (" + response.status + ").");
  return data;
}
function showSignedIn(data) {
  testerCredential = data.credential;
  testerName = data.tester.username;
  byId("auth-panel").classList.add("tester-hidden");
  byId("game-panel").classList.remove("tester-hidden");
  byId("tester-identity").textContent = "Signed in as " + data.tester.display_name + " (" + data.tester.username + ") · ISOLATED TEST WORLD";
  byId("command-output").textContent = "Tester session ready. Type help to view available commands.";
  setStatus("command-status", "Session expires: " + data.expires_at);
  byId("command-input").focus();
}
byId("sign-in-form").addEventListener("submit", async event => {
  event.preventDefault(); setStatus("auth-status","Signing in…");
  try {
    const data = await request("/api/tester/sign-in", {method:"POST",body:JSON.stringify({
      username:byId("login-username").value, password:byId("login-password").value
    })});
    byId("login-password").value = "";
    showSignedIn(data);
  } catch (error) { setStatus("auth-status",error.message); }
});
byId("register-form").addEventListener("submit", async event => {
  event.preventDefault(); setStatus("auth-status","Creating individual tester account…");
  try {
    const data = await request("/api/tester/register", {method:"POST",body:JSON.stringify({
      invitation_token:byId("invite-token").value,
      username:byId("register-username").value,
      display_name:byId("register-name").value,
      password:byId("register-password").value
    })});
    byId("register-password").value = ""; byId("invite-token").value = "";
    showSignedIn(data);
  } catch (error) { setStatus("auth-status",error.message); }
});
byId("invite-form").addEventListener("submit", async event => {
  event.preventDefault(); setStatus("invite-status","Creating invitation…");
  try {
    const response = await fetch(TESTER_API + "/api/tester/admin/invitations", {
      method:"POST", cache:"no-store",
      headers:{"Content-Type":"application/json","Accept":"application/json","X-Tester-Admin-Key":byId("admin-key").value},
      body:JSON.stringify({lifetime_hours:Number(byId("invite-hours").value)})
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.detail || "Invitation could not be created.");
    byId("invite-result").textContent = "One-time invitation token:\n" + data.invitation_token + "\n\nExpires: " + data.expires_at;
    byId("invite-result").classList.remove("tester-hidden");
    byId("admin-key").value = "";
    setStatus("invite-status","Invitation created. Copy and send the token to the intended tester.");
  } catch (error) { setStatus("invite-status",error.message); }
});
byId("command-form").addEventListener("submit", async event => {
  event.preventDefault();
  const command = byId("command-input").value.trim();
  if (!command) return;
  byId("command-input").value = "";
  setStatus("command-status","Running in isolated test world…");
  try {
    const data = await request("/api/tester/command", {method:"POST",body:JSON.stringify({command_text:command})});
    byId("command-output").textContent += "\n\n> " + command + "\n" + data.message;
    setStatus("command-status",data.ok ? "Command completed · " + testerName : "Command rejected · " + testerName);
  } catch (error) {
    setStatus("command-status",error.message);
    if (/session unavailable|401/i.test(error.message)) signOut(false);
  }
});
async function signOut(callApi = true) {
  if (callApi && testerCredential) {
    try { await request("/api/tester/logout",{method:"POST"}); }
    catch (error) { setStatus("command-status","Sign-out could not be confirmed: " + error.message); return; }
  }
  testerCredential = null; testerName = null;
  byId("game-panel").classList.add("tester-hidden");
  byId("auth-panel").classList.remove("tester-hidden");
  byId("command-output").textContent = "Signed out.";
  setStatus("auth-status","You are signed out.");
}
byId("sign-out").addEventListener("click",()=>signOut(true));
