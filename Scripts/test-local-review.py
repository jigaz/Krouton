#!/usr/bin/env python3
"""Tests for the host fleet in local-review.py, against fake Ollama servers (no model needed).

    python3 Scripts/test-local-review.py
"""

# MARK: - Fake Ollama

import importlib.util
import json
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

spec = importlib.util.spec_from_file_location("local_review", Path(__file__).resolve().parent / "local-review.py")
lr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lr)
lr.PROBE_TIMEOUT = 2


class FakeOllama:
    """An Ollama that lists `models`, answers /api/chat after `delay` seconds with a line naming
    itself, and answers 500 to every chat when `broken`."""

    def __init__(self, name, models=("gpt-oss:20b",), delay=0.0, broken=False):
        self.name, self.models, self.delay, self.broken = name, list(models), delay, broken
        self.chats, self.lock = [], threading.Lock()
        fake = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def reply(self, code, payload):
                body = json.dumps(payload).encode()
                self.send_response(code)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_GET(self):
                self.reply(200, {"models": [{"name": m} for m in fake.models]})

            def do_POST(self):
                request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                with fake.lock:
                    fake.chats.append(request["model"])
                time.sleep(fake.delay)
                if fake.broken:
                    return self.reply(500, {"error": "boom"})
                self.reply(200, {"message": {"content": f"line 3 handled by {fake.name}"}})

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def stop(self):
        self.server.shutdown()
        self.server.server_close()


def run_jobs(hosts, count):
    fleet = lr.Fleet(hosts)
    jobs = [fleet.submit(lambda host, i=i: (i, lr.ask(f"m{i}", host)), f"job{i}") for i in range(count)]
    try:
        return [job.wait() for job in jobs]
    finally:
        fleet.close()


# MARK: - Tests

class HostParsing(unittest.TestCase):
    def test_entries(self):
        hosts = lr.parse_hosts("a.local:11434, http://b.local:11434=qwen3:8b ,http://c:1*3,http://d:2=m:x*2,")
        self.assertEqual([(h.url, h.model, h.slots) for h in hosts], [
            ("http://a.local:11434", lr.MODEL, 1), ("http://b.local:11434", "qwen3:8b", 1),
            ("http://c:1", lr.MODEL, 3), ("http://d:2", "m:x", 2)])

    def test_single_host_default(self):
        hosts = lr.configured_hosts(None)
        self.assertEqual(len(hosts), 1)
        self.assertEqual((hosts[0].model, hosts[0].slots), (lr.MODEL, 1))


class FleetBehaviour(unittest.TestCase):
    def setUp(self):
        self.fakes = []

    def tearDown(self):
        for fake in self.fakes:
            fake.stop()

    def fake(self, *args, **kwargs):
        fake = FakeOllama(*args, **kwargs)
        self.fakes.append(fake)
        return fake

    def test_probe_skips_unreachable_and_missing_model(self):
        good, wrong = self.fake("good"), self.fake("wrong", models=["other:1b"])
        dead = self.fake("dead")
        dead.stop()
        hosts = lr.parse_hosts(",".join([good.url, wrong.url, dead.url]), "gpt-oss:20b")
        self.assertIsNone(lr.probe(hosts[0]))
        self.assertIn("not pulled", lr.probe(hosts[1]))
        self.assertIn("unreachable", lr.probe(hosts[2]))
        self.assertEqual([h.url for h in lr.usable_hosts(hosts)], [good.url])

    def test_order_kept_and_work_spread(self):
        slow, quick = self.fake("slow", delay=0.15), self.fake("quick", delay=0.01)
        hosts = lr.parse_hosts(f"{slow.url},{quick.url}")
        results = run_jobs(hosts, 8)
        self.assertEqual([value[0] for value, _ in results], list(range(8)))
        self.assertTrue(slow.chats and quick.chats)
        self.assertGreater(len(quick.chats), len(slow.chats))  # the free host takes more
        self.assertEqual({host.url for _, host in results}, {slow.url, quick.url})

    def test_failing_host_dropped_and_job_retried_once(self):
        bad, good = self.fake("bad", broken=True), self.fake("good", delay=0.02)
        hosts = lr.parse_hosts(f"{bad.url},{good.url}")
        results = run_jobs(hosts, 6)
        self.assertEqual([value[0] for value, _ in results], list(range(6)))
        self.assertTrue(all(host.url == good.url for _, host in results))
        self.assertEqual(len(bad.chats), 1)  # tried once, then never again
        self.assertTrue(hosts[0].dead)

    def test_job_fails_when_every_host_fails(self):
        a, b = self.fake("a", broken=True), self.fake("b", broken=True)
        fleet = lr.Fleet(lr.parse_hosts(f"{a.url},{b.url}"))
        job = fleet.submit(lambda host: lr.ask("x", host), "x")
        with self.assertRaises(lr.JobFailed):
            job.wait()
        fleet.close()
        self.assertEqual(len(a.chats) + len(b.chats), 2)  # one retry, no more

    def test_per_host_model_and_slots(self):
        a, b = self.fake("a", models=["gpt-oss:20b"], delay=0.05), self.fake("b", models=["qwen3:8b"], delay=0.05)
        hosts = lr.parse_hosts(f"{a.url}*2,{b.url}=qwen3:8b")
        run_jobs(hosts, 6)
        self.assertEqual(set(a.chats), {"gpt-oss:20b"})
        self.assertEqual(set(b.chats), {"qwen3:8b"})


if __name__ == "__main__":
    unittest.main(verbosity=2)
