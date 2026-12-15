import test from "node:test";
import assert from "node:assert/strict";
import { Recovery } from "../src/recovery.ts";

function setup(keep = async () => {}) {
  const state = { version: "", built: [], sent: [], report: [] };
  state.job = new Recovery({
    version: () => state.version,
    items: () => {
      state.built.push(state.version);
      return [state.version];
    },
    keep: async (items) => {
      state.sent.push(items);
      await keep(items);
    },
    report: (note, warning) => state.report.push({ note, warning }),
  });
  return state;
}

test("waits for quiet, encodes only changed buffers, and rearms after clean", async () => {
  const s = setup();
  const tick = (n) => s.job.tick(n);
  await tick(0);
  s.version = "a";
  await tick(1000);
  s.version = "b";
  await tick(2000);
  await tick(4999);
  assert.deepEqual(s.built, []);
  await tick(5000);
  await tick(15000);
  s.version = undefined;
  await tick(30000);
  s.version = "b";
  await tick(31000);
  assert.deepEqual(s.sent, [["b"]]);
  s.version = "";
  await tick(34000);
  s.version = "b";
  await tick(35000);
  await tick(38000);
  assert.deepEqual(s.sent, [["b"], ["b"]]);
  assert.match(s.report.at(-1).note, /Last local copy/);
});

test("continuous typing still produces periodic recovery copies", async () => {
  const s = setup();
  for (let i = 0; i < 44; i++) {
    s.version = "draft" + i;
    await s.job.tick(i * 1000);
  }
  assert.deepEqual(s.sent, [["draft20"], ["draft41"]]);
  await s.job.tick(46000);
  assert.deepEqual(s.sent.at(-1), ["draft43"]);
});

test("one worker at a time, and stopping suppresses stale replies", async () => {
  let finish;
  const s = setup(
    () =>
      new Promise((resolve) => {
        finish = resolve;
      }),
  );
  s.version = "first";
  await s.job.tick(0);
  const pending = s.job.tick(3000);
  s.version = "second";
  await s.job.tick(4000);
  await s.job.tick(8000);
  assert.equal(s.sent.length, 1);
  finish();
  await pending;
  await s.job.tick(9000);
  const second = s.job.tick(12000);
  s.job.stop();
  finish();
  await second;
  await s.job.tick(40000);
  assert.deepEqual(s.sent, [["first"], ["second"]]);
  assert.equal(s.report.length, 1);
});

test("retries a failed disk write, reports once, and a later version can succeed", async () => {
  const s = setup(async ([v]) => {
    if (v === "bad") throw Error("unavailable");
  });
  s.version = "bad";
  for (let t = 0; t <= 44000; t += 1000) await s.job.tick(t);
  assert.deepEqual(s.built, ["bad", "bad"]);
  assert.equal(s.report.length, 1);
  assert.equal(s.report[0].warning, true);
  s.version = "ok";
  await s.job.tick(45000);
  await s.job.tick(48000);
  assert.deepEqual(s.sent.at(-1), ["ok"]);
  assert.match(s.report[1].note, /Last local copy/);
});
