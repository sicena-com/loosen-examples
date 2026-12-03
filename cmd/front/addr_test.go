package main

import "testing"

func TestAnEmptyAddressIsRefused(t *testing.T) {
	if checkAddr("") == nil {
		t.Error("an unset FRONT_ADDR must stop the front, not open port 80 on every interface")
	}
	if err := checkAddr("127.0.0.1:8086"); err != nil {
		t.Error(err)
	}
}
