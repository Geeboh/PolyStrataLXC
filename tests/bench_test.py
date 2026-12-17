import io,json,runpy,contextlib
from unittest.mock import patch
class Client:
    def open(self,req,timeout):
        data={'data':[{'id':'test'}]} if req.data is None else {
            'choices':[{'message':{'content':'2 3 5'}}], 'usage':{'completion_tokens':3}}
        return io.BytesIO(json.dumps(data).encode())
out=io.StringIO()
with patch('urllib.request.build_opener',return_value=Client()), contextlib.redirect_stdout(out):
    runpy.run_path('scripts/benchmark.py')
rows=[json.loads(x) for x in out.getvalue().splitlines()]
assert len(rows)==5 and rows[0]['warmup'] and not rows[1]['warmup']
assert rows[-1]['median_end_to_end_tps']>0
