# Block vectors of the benchmark with onnxruntime: see README.md.
import os, sys, time, numpy as np, onnxruntime as ort
ids_path, out_path = sys.argv[1], sys.argv[2]
model = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'ia', 'embeddings', 'bge-micro-onnx', 'model.onnx')
s = ort.InferenceSession(model)
rows = [ [int(x) for x in l.split()] for l in open(ids_path) ]
n = len(rows)
order = sorted(range(n), key=lambda i: len(rows[i]))
scales = np.zeros(n, dtype=np.float32); q = np.zeros((n, 384), dtype=np.int8)
t0 = time.time(); B = 64; done = 0
for start in range(0, n, B):
    batch = [i for i in order[start:start+B] if rows[i]]
    if not batch: continue
    L = max(len(rows[i]) for i in batch)
    ids = np.zeros((len(batch), L), dtype=np.int64); mask = np.zeros_like(ids)
    for k, i in enumerate(batch):
        ids[k, :len(rows[i])] = rows[i]; mask[k, :len(rows[i])] = 1
    tok = s.run(['token_embeddings'], {'input_ids': ids, 'attention_mask': mask})[0]
    m = (tok * mask[:, :, None]).sum(1) / mask.sum(1, keepdims=True)
    m /= np.linalg.norm(m, axis=1, keepdims=True)
    mx = np.abs(m).max(1); sc = mx / 127
    for k, i in enumerate(batch):
        scales[i] = sc[k]; q[i] = np.clip(np.round(m[k] / sc[k]), -127, 127).astype(np.int8)
    done += len(batch)
    if start // B % 500 == 0: print(done, f'{time.time()-t0:.0f}s', flush=True)
with open(out_path, 'wb') as f:
    for i in range(n):
        f.write(scales[i].tobytes()); f.write(q[i].tobytes())
print('done', n, f'{time.time()-t0:.0f}s')
