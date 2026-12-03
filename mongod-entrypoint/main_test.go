package main

import (
	"reflect"
	"testing"
)

func TestFlags(t *testing.T) {
	args := []string{"--bind_ip_all", "--port", "27018", "--dbpath=/d", "--auth", "--replSet", "rs0"}
	if value(args, "--dbpath", "/data/db") != "/d" || value(args, "--port", "") != "27018" {
		t.Fatal("value")
	}
	if !has(args, "--auth") || has(args, "--keyFile") {
		t.Fatal("has")
	}
	got := withoutValue(withoutValue(without(args, "--auth", "--bind_ip_all"), "--port"), "--replSet")
	if want := []string{"--dbpath=/d"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
}

func TestBSON(t *testing.T) {
	b, err := encode(doc{{"ok", "x"}, {"n", int32(7)}, {"roles", []any{doc{{"role", "root"}}}}})
	if err != nil {
		t.Fatal(err)
	}
	d, err := decode(b)
	if err != nil {
		t.Fatal(err)
	}
	if d["ok"] != "x" || d["n"] != int32(7) {
		t.Fatalf("decoded %v", d)
	}
	if _, err := decode(b[:len(b)-3]); err == nil {
		t.Fatal("truncated document decoded")
	}
}
