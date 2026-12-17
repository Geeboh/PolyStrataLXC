"""Loopback only. No private prompts or generated content written to logs."""
import json, time, urllib.request, statistics
base = 'http://127.0.0.1:8080/v1/'
client = urllib.request.build_opener(urllib.request.ProxyHandler({}))
def call(path, body=None):
    req = urllib.request.Request(base+path, None if body is None else json.dumps(body).encode(),
                                 {'Content-Type':'application/json'})
    with client.open(req, timeout=300) as response:
        return json.load(response)
models = call('models')['data']
if len(models) != 1:
    raise SystemExit('Start just one model before benchmarking')
model = models[0]['id']
rates = []
for i in range(4):
    start = time.monotonic()
    result = call('chat/completions', dict(model=model, stream=False, temperature=0,
        max_tokens=256, messages=[dict(role='user', content='List the first 100 prime numbers with their indices, one per line.')]))
    elapsed = time.monotonic()-start
    message = result['choices'][0]['message']
    if not message.get('content'):
        raise SystemExit('No visible answer. Inspect reasoning and token budget.')
    tokens = result['usage']['completion_tokens']
    if tokens <= 0:
        raise SystemExit('Invalid token count')
    rate = tokens/elapsed
    if i:
        rates.append(rate)
    print(json.dumps(dict(model=model,warmup=i==0,seconds=elapsed,completion_tokens=tokens,
                          end_to_end_tps=rate,timings=result.get('timings'))),flush=True)
print(json.dumps(dict(median_end_to_end_tps=statistics.median(rates))))
