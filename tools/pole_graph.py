# Graph of the vanilla utility poles: which pole is wired to which. Input is
# the scan of map_pylons.py with prefix appliances_com_01; poles are bases 88/94
# on level 0, wires 96..135 on level 2.
#   python -I pole_graph.py com.json graph.json
import json, sys, collections, math
d = json.load(open(sys.argv[1]))
idx = lambda n: int(n.rsplit('_', 1)[1])
poles = sorted(set((e[0], e[1]) for e in d if e[2] == 0 and idx(e[3]) in (88, 94)))
wires = set((e[0], e[1]) for e in d if e[2] == 2 and 96 <= idx(e[3]) <= 135)
owner = {}
q = collections.deque()
for i, p in enumerate(poles):
    owner[p] = i; q.append(p)
N8 = [(dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if dx or dy]
edges = set()
while q:
    a = q.popleft(); oa = owner[a]
    for dx, dy in N8:
        b = (a[0] + dx, a[1] + dy)
        ob = owner.get(b)
        if ob is None:
            if b in wires:
                owner[b] = oa; q.append(b)
        elif ob != oa:
            edges.add((min(oa, ob), max(oa, ob)))
deg = collections.Counter()
for a, b in edges: deg[a] += 1; deg[b] += 1
print('poles', len(poles), 'edges', len(edges))
print('degree hist', sorted(collections.Counter(deg[i] for i in range(len(poles))).items()))
L = sorted(math.hypot(poles[a][0]-poles[b][0], poles[a][1]-poles[b][1]) for a, b in edges)
print('edge len min/med/p90/max', round(L[0]), round(L[len(L)//2]), round(L[int(len(L)*.9)]), round(L[-1]))
print('deg>=5', [poles[i] for i in range(len(poles)) if deg[i] >= 5][:10])
json.dump({'poles': poles, 'edges': sorted(edges)}, open(sys.argv[2], 'w'))
