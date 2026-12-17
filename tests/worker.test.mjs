import assert from "node:assert/strict";
import test from "node:test";
import worker from "../src/worker.js";

function env() {
  const store = new Map();
  return { GROUP_CODE: "rahasia",
    GROUP_KV: { get: async k => store.get(k) ?? null,
                put: async (k, v) => store.set(k, v) } };
}
const req = (path, body, code = "rahasia") => new Request(
  "https://group.test" + path, { method: body ? "POST" : "GET",
    headers: { "x-group-code": code, "content-type": "application/json" },
    body: body ? JSON.stringify(body) : undefined });

test("kode salah ditolak", async () => {
  const res = await worker.fetch(req("/api/state", null, "salah"), env());
  assert.equal(res.status, 401);
});

test("join, pesan, tugas, catatan", async () => {
  const e = env();
  let res = await worker.fetch(req("/api/join",
    { name: "Zoro", role: "Engineer" }), e);
  assert.equal((await res.json()).member.name, "Zoro");
  res = await worker.fetch(req("/api/message",
    { from: "Zoro", text: "Siap, Boss." }), e);
  assert.equal((await res.json()).message.from, "Zoro");
  res = await worker.fetch(req("/api/task",
    { title: "Audit skripsi", assignee: "Zoro" }), e);
  const tasks = (await res.json()).tasks;
  assert.equal(tasks[0].status, "open");
  res = await worker.fetch(req("/api/task",
    { action: "done", id: tasks[0].id }), e);
  assert.equal((await res.json()).tasks[0].status, "done");
  res = await worker.fetch(req("/api/state"), e);
  const state = await res.json();
  assert.equal(state.members.length, 2);
  assert.ok(state.messages.some(m => m.text.includes("Siap")));
});

test("reaksi toggle dan balas-kutip", async () => {
  const e = env();
  let res = await worker.fetch(req("/api/message",
    { from: "Scout", text: "Halo grup" }), e);
  const first = (await res.json()).message;
  res = await worker.fetch(req("/api/message",
    { from: "Zoro", text: "Hadir", replyTo: first.id }), e);
  assert.equal((await res.json()).message.replyTo, first.id);
  res = await worker.fetch(req("/api/reaction",
    { messageId: first.id, emoji: "👍", from: "Zoro" }), e);
  assert.deepEqual((await res.json()).reactions, { "👍": ["Zoro"] });
  res = await worker.fetch(req("/api/reaction",
    { messageId: first.id, emoji: "👍", from: "Zoro" }), e);
  assert.deepEqual((await res.json()).reactions, {});
});

test("lampiran file unggah dan unduh", async () => {
  const e = env();
  const data = Buffer.from("halo file").toString("base64");
  let res = await worker.fetch(req("/api/file",
    { name: "catatan.txt", mime: "text/plain", data }), e);
  const attachment = (await res.json()).attachment;
  assert.equal(attachment.name, "catatan.txt");
  res = await worker.fetch(req("/api/message",
    { from: "Boss", text: "cek file", attachment }), e);
  assert.equal((await res.json()).message.attachment.id,
    attachment.id);
  res = await worker.fetch(
    req("/api/file/" + attachment.id), e);
  assert.equal(await res.text(), "halo file");
});

test("1 akun banyak agent di relay", async () => {
  const e = env();
  let res = await worker.fetch(req("/api/agent",
    { name: "Arsitek", account: "Scout", role: "Desain" }), e);
  assert.equal((await res.json()).agent.account, "Scout");
  res = await worker.fetch(req("/api/message",
    { from: "Arsitek", text: "@QA tolong uji rancangan ini" }), e);
  const message = (await res.json()).message;
  assert.equal(message.agentOf, "Scout");
  res = await worker.fetch(req("/api/state"), e);
  const state = await res.json();
  assert.ok(state.agents.some(a => a.name === "QA" &&
    a.account === "Scout"));
});
