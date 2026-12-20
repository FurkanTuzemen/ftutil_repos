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
