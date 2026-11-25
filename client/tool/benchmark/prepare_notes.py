"""50 000 notes from Simple English Wikipedia, for test/benchmark.

    python prepare_notes.py train.parquet notes.jsonl

train.parquet: https://huggingface.co/datasets/pszemraj/simple_wikipedia
(Apache-2.0). Needs pyarrow. Articles are taken at random (seed 42), at most
6 paragraphs of at most 600 characters each, titles unique.
"""
import json
import random
import re
import sys

import pyarrow.parquet as pq

table = pq.read_table(sys.argv[1], columns=['title', 'text'])
titles = table.column('title').to_pylist()
texts = table.column('text').to_pylist()
order = list(range(len(titles)))
random.Random(42).shuffle(order)
seen = set()
count = 0
with open(sys.argv[2], 'w') as out:
    for i in order:
        title = (titles[i] or '').strip()
        if not title or title.lower() in seen:
            continue
        paragraphs = [p.strip() for p in re.split(r'\n+', texts[i] or '') if len(p.strip()) >= 20]
        if not paragraphs:
            continue
        seen.add(title.lower())
        out.write(json.dumps({'title': title, 'blocks': [p[:600] for p in paragraphs[:6]]}, ensure_ascii=False) + '\n')
        count += 1
        if count == 50000:
            break
print('notes', count)
