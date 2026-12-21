package integrity

import "testing"

func TestVerifyClean(t *testing.T) {
src := []Event{
{Pipeline: "a", Key: "k1", Seq: 1},
{Pipeline: "a", Key: "k1", Seq: 2},
{Pipeline: "a", Key: "k2", Seq: 1},
}
sink := []Event{
{Pipeline: "a", Key: "k1", Seq: 1},
{Pipeline: "a", Key: "k1", Seq: 2},
{Pipeline: "a", Key: "k2", Seq: 1},
}
rep := Verify("a", src, sink)
if !rep.Clean() {
t.Fatalf("expected clean report, got %+v", rep)
}
}

func TestVerifyDetectsLoss(t *testing.T) {
src := []Event{
{Pipeline: "a", Key: "k1", Seq: 1},
{Pipeline: "a", Key: "k1", Seq: 2},
}
sink := []Event{
{Pipeline: "a", Key: "k1", Seq: 1},
}
rep := Verify("a", src, sink)
if len(rep.Lost) != 1 || rep.Lost[0].Seq != 2 {
t.Fatalf("expected lost seq 2, got %+v", rep.Lost)
}
}

func TestVerifyDetectsDuplicate(t *testing.T) {
src := []Event{
{Pipeline: "b", Key: "k1", Seq: 1},
}
sink := []Event{
{Pipeline: "b", Key: "k1", Seq: 1},
{Pipeline: "b", Key: "k1", Seq: 1},
}
rep := Verify("b", src, sink)
if len(rep.Duplicates) != 1 || rep.Duplicates[0].Seq != 1 {
t.Fatalf("expected duplicate seq 1, got %+v", rep.Duplicates)
}
}

func TestVerifyDetectsOutOfOrder(t *testing.T) {
src := []Event{
{Pipeline: "c", Key: "k1", Seq: 1},
{Pipeline: "c", Key: "k1", Seq: 2},
}
sink := []Event{
{Pipeline: "c", Key: "k1", Seq: 2},
{Pipeline: "c", Key: "k1", Seq: 1},
}
rep := Verify("c", src, sink)
if len(rep.OutOfOrderKey) != 1 || rep.OutOfOrderKey[0] != "k1" {
t.Fatalf("expected out-of-order key k1, got %+v", rep.OutOfOrderKey)
}
}
