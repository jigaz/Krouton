# Local review on several Macs

Status: current, 2026-12-01. The host spreading is tested against fake Ollama servers
(`python3 Scripts/test-local-review.py`), not yet on the three real Macs.

`Scripts/local-review.py` reviews a branch with a model served by [Ollama](https://ollama.com). One Mac does
about 20 tokens a second, so a big diff is slow. With several Macs the script runs the jobs in
parallel: each Mac runs its own Ollama and every job (one request per changed file, one more for the
concurrency pass, or one `--self-test` case) goes to whichever host is free. Output keeps the order of
the files and says which host reviewed each one.

## Using it

```sh
export KROUTON_REVIEW_HOSTS="http://abies.local:11434,http://layia.local:11434,http://losa.local:11434=qwen3:8b"
python3 Scripts/local-review.py              # review this branch
python3 Scripts/local-review.py --self-test  # per-host scores on the planted bugs
python3 Scripts/local-review.py --dry-run    # probe the hosts and list the jobs, call no model
```

- Each entry is `url[=model][*slots]`. `=model` gives that host its own model (default
  `KROUTON_REVIEW_MODEL`, `gpt-oss:20b`); `*2` lets it take two requests at once (default 1, which is right
  for a Mac whose memory holds one model and whose speed does not grow with parallel requests).
- `--hosts "..."` is the same as the variable. Without either, `OLLAMA_HOST` names the one host, as before.
- Before starting, each host is asked for `/api/tags` (5 s, `KROUTON_REVIEW_PROBE_TIMEOUT`). A host that
  does not answer, or lacks its model, is skipped with a one-line note on stderr.
- A host that fails or times out during a job is not used again, and the job is retried once on another
  host. A job that fails twice, or has no host left, prints as "No answer".
- Comparing models: put a different model on one host and read the `Reviewed by` line, or run
  `--self-test` and compare the per-host totals. In `--self-test` a case runs whole on one host, so each
  host's score is its own.
- One host behaves exactly as before: no `Reviewed by` line, same header.

## Setting up each Mac

Do this on Abies, Layia and Losa. Abies and Layia run `gpt-oss:20b`; Losa is the laptop and may be asleep.

1. `brew install ollama`
2. Make it listen on the LAN. Ollama binds 127.0.0.1:11434 by default, and `OLLAMA_HOST` changes that
   ([Ollama FAQ](https://docs.ollama.com/faq)).
   - Ollama menu-bar app: quit it, run `launchctl setenv OLLAMA_HOST "0.0.0.0:11434"`, start it again (the
     FAQ's macOS instructions). This setting does not survive a reboot unless you repeat it at login.
   - Headless Layia, run by hand or by `brew services`: start the server with the variable, for example
     `OLLAMA_HOST=0.0.0.0:11434 ollama serve`. For a service that keeps it across reboots, add
     `OLLAMA_HOST` under `EnvironmentVariables` in the launchd plist that runs `ollama serve`
     (`brew services info ollama` shows which; I have not checked how brew regenerates it, so look
     after the next `brew upgrade`).
3. Pull the model: `ollama pull gpt-oss:20b` (Layia, Abies); `ollama pull qwen3:8b` (Losa).
4. Check from another Mac: `curl http://layia.local:11434/api/tags` should list the model. Use IP addresses
   if `.local` names are flaky on the USB adapter's interface.

### Which model fits 16 GB

- `gpt-oss:20b` needs about 13 to 14 GB, and its Ollama page says it runs in as little as 16 GB. That is
  fine on headless Layia, which runs nothing else. On Losa it leaves almost nothing for macOS, the
  browser and the 32k context, so expect swapping.
- For Losa use a smaller model such as `qwen3:8b` (a 5.2 GB download on its
  [Ollama page](https://registry.ollama.ai/library/qwen3:8b)). Treat it as a different reviewer: run
  `--self-test` before trusting it, since a smaller model will catch fewer of the planted bugs.
  The self-test is the way to decide, not the model's name.
- Abies (24 GB) runs `gpt-oss:20b` with room to spare but is the daily driver; give it `*1` and
  expect it to be slower while you work.

### Exposure

Ollama has no authentication. With `OLLAMA_HOST=0.0.0.0` anyone who can reach port 11434 can use the
Mac's GPU and pull or delete models. Keep the three Macs on the home LAN, do not forward the port on the
router, and leave the macOS firewall on (allow `ollama` for incoming connections). Review requests carry
your source code over the LAN in plain HTTP, which is fine at home and not on a shared network.

## One model across the Macs

[exo](https://github.com/exo-explore/exo) runs one model split over several Macs, using MLX distributed.
It is not the default here:

- Its low-latency path is RDMA over Thunderbolt 5, which its README lists for Macs with Thunderbolt 5
  (M4 Pro mini, M4 Max, M3 Ultra) on macOS 26.2. None of these three Macs has Thunderbolt 5. Over
  Ethernet exo works but every token crosses the network between layers or shards, and its README gives no
  latency or bandwidth figures for Ethernet.
- The three Macs hold 56 GB together (24 + 16 + 16), less what macOS needs. That is still small for the bigger
  models exo is for, and the laptop may sleep mid-run, which would stall the whole model.
- Review work splits into independent files, so running separate models in parallel loses nothing.

Reconsider if one model larger than a single Mac's memory becomes necessary, or if Thunderbolt 5 Macs join.
