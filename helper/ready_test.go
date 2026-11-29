package main

import (
	"reflect"
	"tailscale.com/tailcfg"
	"testing"
)

func TestReadyFields(t *testing.T) {
	got := readyFields("tcA", "tcFull", 9, "Dallas")
	want := map[string]string{"address": "tcA", "fullAddress": "tcFull", "region": "9", "regionName": "Dallas"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
}

func TestPickRegionName(t *testing.T) {
	for _, c := range []struct {
		r    *tailcfg.DERPRegion
		want string
	}{
		{&tailcfg.DERPRegion{RegionName: "Dallas", RegionCode: "dfw"}, "Dallas"},
		{&tailcfg.DERPRegion{RegionCode: "dfw"}, "dfw"},
		{&tailcfg.DERPRegion{}, "9"},
		{nil, "9"},
	} {
		if got := pickRegionName(c.r, 9); got != c.want {
			t.Errorf("%+v: got %q, want %q", c.r, got, c.want)
		}
	}
}
