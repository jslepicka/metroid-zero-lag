"""Search for a stage 2 layout (build.py --repack): which free region each unpinned code piece goes in.

Fills one region at a time as fully as possible (subset sum), with randomized retries from a fixed seed, so the
result is repeatable; restricted pieces (work-RAM only, fixed-bank only) go first. If no attempt places every
piece, an exact search fills the regions one at a time (by_region), then annealing and a piece-by-piece search.
"""
import random


def pack(cs, size, free, fits, tries=1500, max_nodes=2000000):
    """cs: [(name, pin, body, kind)]; size: {name: bytes}; free: [[lo, hi, region kind]];
    fits(name, kind, region kind) -> bool. Returns {name: address}."""
    import os
    tries = int(os.environ.get('PACK_TRIES', tries))         # more randomized attempts when the default finds none
    max_nodes = int(os.environ.get('PACK_NODES', max_nodes))  # a longer exact search
    WARM = {}
    if os.environ.get('PACK_FROM'):                     # a previous layout.py to start the annealing from
        g_ = {}; exec(open(os.environ['PACK_FROM']).read(), g_); WARM = g_['LAYOUT']
    org = {}
    free = [list(r) for r in free]
    for name, pin, body, kind in cs:                     # pinned pieces take their own addresses
        if pin is None: continue
        org[name] = pin
        for r in free:
            if r[0] <= pin <= r[1]:
                assert pin + size[name] - 1 <= r[1], ('pinned piece overflows', name)
                if pin == r[0]: r[0] = pin + size[name]
                else: raise SystemExit('pinned piece not at region start: ' + name)
                break
    items = [c for c in cs if c[1] is None]
    ok = lambda c, r: fits(c[0], c[3], r[2])
    rng = random.Random(7)
    best = None
    for attempt in range(tries):
        regs = [list(r) for r in free]
        order = sorted(range(len(regs)), key=lambda q: (regs[q][1] - regs[q][0]) * (-1 if attempt % 2 else 1) + (rng.random() * 40 if attempt > 1 else 0))
        if attempt:
            for _ in range(attempt % 7):
                a_, b_ = rng.randrange(len(order)), rng.randrange(len(order)); order[a_], order[b_] = order[b_], order[a_]
        left_items = list(items); og = {}
        bigfirst = attempt % 3 == 2                      # every third attempt: all pieces of 40+ bytes first, best fit
        for c in sorted([c for c in items if c[0].endswith('_W') or c[3] == 'fixed' or (bigfirst and size[c[0]] >= 40)], key=lambda c: -size[c[0]]):
            cand = [r for r in regs if ok(c, r) and r[1] - r[0] + 1 >= size[c[0]]]
            if not cand: break
            r = min(cand, key=lambda r: (r[1] - r[0] + 1 - size[c[0]]) + (rng.random() * 60 if attempt else 0))
            og[c[0]] = r[0]; r[0] += size[c[0]]; left_items.remove(c)
        for q in order:
            r = regs[q]; cap = r[1] - r[0] + 1
            cand = [c for c in left_items if ok(c, r) and size[c[0]] <= cap]
            if not cand: continue
            if attempt: rng.shuffle(cand)
            cand.sort(key=lambda c: (not c[0].endswith('_W'), c[3] != 'fixed'))
            reach = {0: []}
            for c in cand:
                n = size[c[0]]
                for s0, lst in list(reach.items()):
                    t = s0 + n
                    if t <= cap and t not in reach: reach[t] = lst + [c]
            for c in reach[max(reach)]:
                og[c[0]] = r[0]; r[0] += size[c[0]]; left_items.remove(c)
        if not left_items:
            best = og; break
    if best is None:
        best = by_region(items, size, free, ok)
    if best is None:                                     # annealing: move or swap pieces until nothing overflows
        its = list(items); n = len(its); R = len(free)
        capv = [r[1] - r[0] + 1 for r in free]
        allow = [[q for q in range(R) if ok(c, free[q]) and capv[q] >= size[c[0]]] for c in its]
        sz = [size[c[0]] for c in its]
        if all(allow):
            for seed in range(40):
                rg = random.Random(100 + seed)
                asg = [rg.choice(a) for a in allow]; use = [0] * R
                if WARM:                                 # PACK_FROM: start from that layout's regions
                    for i, c in enumerate(its):
                        a0 = WARM.get(c[0], (None,))[0]
                        q0 = [q for q in allow[i] if a0 is not None and free[q][0] <= a0 <= free[q][1]]
                        if q0: asg[i] = q0[0]
                for i in range(n): use[asg[i]] += sz[i]
                over = lambda q: max(0, use[q] - capv[q])
                cost = sum(over(q) for q in range(R)); T = 30.0
                for step in range(400000):
                    if cost == 0: break
                    i = rg.randrange(n); q0 = asg[i]
                    if rg.random() < 0.5 or n < 2:
                        q1 = rg.choice(allow[i])
                        if q1 == q0: continue
                        before = over(q0) + over(q1)
                        use[q0] -= sz[i]; use[q1] += sz[i]
                        d = over(q0) + over(q1) - before
                        if d <= 0 or rg.random() < 2.718281828 ** (-d / T): asg[i] = q1; cost += d
                        else: use[q0] += sz[i]; use[q1] -= sz[i]
                    else:
                        j = rg.randrange(n); q1 = asg[j]
                        if q1 == q0 or q1 not in allow[i] or q0 not in allow[j]: continue
                        before = over(q0) + over(q1)
                        use[q0] += sz[j] - sz[i]; use[q1] += sz[i] - sz[j]
                        d = over(q0) + over(q1) - before
                        if d <= 0 or rg.random() < 2.718281828 ** (-d / T): asg[i], asg[j] = q1, q0; cost += d
                        else: use[q0] -= sz[j] - sz[i]; use[q1] -= sz[i] - sz[j]
                    T = max(0.3, T * 0.99998)
                if cost == 0:
                    nxt = [r[0] for r in free]; best = {}
                    for i in sorted(range(n), key=lambda i: -sz[i]):
                        best[its[i][0]] = nxt[asg[i]]; nxt[asg[i]] += sz[i]
                    break
    if best is None:
        its = sorted(items, key=lambda c: -size[c[0]])
        kinds_of = [tuple(k for k in ('pad', 'apad', 'fixed', 'wram', 'wram_t') if ok(c, [0, 0, k])) for c in its]
        seen = set(); nodes = [0]; place_ = {}
        def dfs(i, caps):
            if i == len(its): return True
            nodes[0] += 1
            if nodes[0] > max_nodes: return False
            key = (i, tuple(sorted((c, k) for c, k, q in caps)))
            if key in seen: return False
            n = size[its[i][0]]
            if sum(c for c, k, q in caps if k in kinds_of[i]) < n: seen.add(key); return False
            tried = set()
            for idx in sorted(range(len(caps)), key=lambda j: caps[j][0]):
                c, k, q = caps[idx]
                if k not in kinds_of[i] or c < n or (c, k) in tried: continue
                tried.add((c, k))
                caps2 = list(caps); caps2[idx] = (c - n, k, q)
                place_[its[i][0]] = (q, c)
                if dfs(i + 1, caps2): return True
            seen.add(key)
            return False
        if dfs(0, [(r[1] - r[0] + 1, r[2], qi) for qi, r in enumerate(free)]):
            used = {qi: free[qi][0] for qi in range(len(free))}
            best = {}
            for c in its:
                qi, cap = place_[c[0]]
                best[c[0]] = used[qi]; used[qi] += size[c[0]]
    if best is None:
        import os
        if os.environ.get('SLACK'):
            for k in ('pad', 'apad', 'fixed', 'wram', 'wram_t'):
                print(' regions', k, sorted((r[1] - r[0] + 1 for r in free if r[2] == k), reverse=True))
            print(' pieces', sorted(((size[c[0]], c[0], c[3]) for c in items), reverse=True))
        raise SystemExit('no layout found for %d bytes of unpinned code' % sum(size[c[0]] for c in items))
    org.update(best)
    return org


def by_region(items, size, free, ok):
    """Exact search, one region at a time from the smallest: each region takes a multiset of the remaining pieces
    that may go there, best fill first, and the bytes left unused in the regions filled so far may not exceed the
    total slack. Pieces of one size and one set of allowed regions are interchangeable. None if no layout exists."""
    import sys
    from itertools import combinations
    K = ('pad', 'apad', 'fixed', 'wram', 'wram_t')
    types = {}
    for c in items: types.setdefault((size[c[0]], frozenset(k for k in K if ok(c, [0, 0, k]))), []).append(c[0])
    T = sorted(types, key=lambda t: -t[0]); cnt0 = tuple(len(types[t]) for t in T)
    bins = sorted(range(len(free)), key=lambda q: (free[q][1] - free[q][0], free[q][2]))
    cap = {q: free[q][1] - free[q][0] + 1 for q in bins}
    slack = sum(cap.values()) - sum(t[0] * c for t, c in zip(T, cnt0))
    if slack < 0: return None
    closure = [frozenset(x) for r in range(1, 6) for x in combinations(K, r)]
    seen = set(); plan = {}
    def hall(bi, cnt):                                   # the pieces kept to each set of kinds fit what is left there
        capk = dict.fromkeys(K, 0)
        for q in bins[bi:]: capk[free[q][2]] += cap[q]
        return all(sum(t[0] * c for t, c in zip(T, cnt) if t[1] <= S) <= sum(capk[k] for k in S) for S in closure)
    def fills(q, cnt, budget):
        k = free[q][2]; C = cap[q]; out = []
        idx = [j for j in range(len(T)) if cnt[j] and k in T[j][1] and T[j][0] <= C]
        def rec(p, left, take):
            if left <= budget: out.append((left, tuple(take)))
            for x in range(p, len(idx)):
                j = idx[x]
                if T[j][0] <= left and take.count(j) < cnt[j]:
                    take.append(j); rec(x, left - T[j][0], take); take.pop()
        rec(0, C, [])
        return sorted(out)
    def dfs(bi, cnt, waste):
        if not any(cnt): return True
        if bi == len(bins) or (bi, cnt) in seen: return False
        if hall(bi, cnt):
            q = bins[bi]
            for left, take in fills(q, cnt, slack - waste):
                c2 = list(cnt)
                for j in take: c2[j] -= 1
                plan[q] = take
                if dfs(bi + 1, tuple(c2), waste + left): return True
            plan.pop(q, None)
        seen.add((bi, cnt))
        return False
    sys.setrecursionlimit(max(10000, sys.getrecursionlimit()))
    if not dfs(0, cnt0, 0): return None
    pool = {t: list(v) for t, v in types.items()}; out = {}
    for q in bins:
        a = free[q][0]
        for j in sorted(plan.get(q, ()), key=lambda j: -T[j][0]):
            out[pool[T[j]].pop(0)] = a; a += T[j][0]
    return out
