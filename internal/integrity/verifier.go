package integrity

import "sort"

type Event struct {
Pipeline string
Key      string
Seq      int64
}

type Report struct {
Pipeline      string
SourceCount   int
SinkCount     int
Lost          []Event
Duplicates    []Event
OutOfOrderKey []string
}

func (r Report) Clean() bool {
return len(r.Lost) == 0 && len(r.Duplicates) == 0 && len(r.OutOfOrderKey) == 0
}

func Verify(pipeline string, source, sink []Event) Report {
rep := Report{
Pipeline:    pipeline,
SourceCount: len(source),
SinkCount:   len(sink),
}

srcByKey := make(map[string]map[int64]int)
for _, ev := range source {
if ev.Pipeline != pipeline {
continue
}
if srcByKey[ev.Key] == nil {
srcByKey[ev.Key] = make(map[int64]int)
}
srcByKey[ev.Key][ev.Seq]++
}

sinkByKey := make(map[string][]int64)
sinkCounts := make(map[string]map[int64]int)
for _, ev := range sink {
if ev.Pipeline != pipeline {
continue
}
sinkByKey[ev.Key] = append(sinkByKey[ev.Key], ev.Seq)
if sinkCounts[ev.Key] == nil {
sinkCounts[ev.Key] = make(map[int64]int)
}
sinkCounts[ev.Key][ev.Seq]++
}

keys := make([]string, 0, len(srcByKey))
for k := range srcByKey {
keys = append(keys, k)
}
sort.Strings(keys)

for _, k := range keys {
seqs := srcByKey[k]
seqList := make([]int64, 0, len(seqs))
for s := range seqs {
seqList = append(seqList, s)
}
sort.Slice(seqList, func(i, j int) bool { return seqList[i] < seqList[j] })

for _, s := range seqList {
got := sinkCounts[k][s]
if got == 0 {
rep.Lost = append(rep.Lost, Event{Pipeline: pipeline, Key: k, Seq: s})
} else if got > 1 {
for i := 1; i < got; i++ {
rep.Duplicates = append(rep.Duplicates, Event{Pipeline: pipeline, Key: k, Seq: s})
}
}
}

observed := sinkByKey[k]
for i := 1; i < len(observed); i++ {
if observed[i] < observed[i-1] {
rep.OutOfOrderKey = append(rep.OutOfOrderKey, k)
break
}
}
}

return rep
}
