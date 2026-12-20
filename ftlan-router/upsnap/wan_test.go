package pb

import "testing"

func TestOrder(t *testing.T) {
	for _, order := range [][]string{{"cell", "wan"}, {"wifibak", "cell", "wan"}} {
		if !validOrder(order) {
			t.Fatal(order)
		}
	}
	for _, order := range [][]string{nil, {"wan"}, {"cell", "wan", "wan"}, {"wan", "cell", "cellwifi"}, {"cell", "wan", "unknown"}, {"wan", "cell;echo"}} {
		if validOrder(order) {
			t.Fatal(order)
		}
	}
	count := 0
	var permute func([]string, int)
	permute = func(a []string, start int) {
		if start == len(a) {
			if !validOrder(a) {
				t.Fatal(a)
			}
			count++
		}
		for i := start; i < len(a); i++ {
			a[i], a[start] = a[start], a[i]
			permute(a, start+1)
			a[i], a[start] = a[start], a[i]
		}
	}
	permute([]string{"cell", "cellwifi", "wifibak", "wan"}, 0)
	if count != 24 {
		t.Fatal(count)
	}
}

func TestSamples(t *testing.T) {
	got := parseSamples([]byte("sample cell 7.785 0.94 138.6\nsample wifibak - 4 12.125\nsample wan NaN -1 Inf\nsample other 1 2 3\nsample cellwifi 3\n"))
	if len(got) != 3 || *got["cell"].Download != 7.785 || *got["cell"].Upload != 0.94 || *got["cell"].Ping != 138.6 {
		t.Fatal(got)
	}
	if got["wifibak"].Download != nil || *got["wifibak"].Ping != 12.125 || got["wan"] != (wanSample{}) {
		t.Fatal("Missing and invalid values must stay blank")
	}
}
