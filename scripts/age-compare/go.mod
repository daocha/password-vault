// The one place that pins the official age version PassVault is tested against; build.sh reads it.
module passvault/age-compare

go 1.25.0

require (
	filippo.io/age v1.4.0
	golang.org/x/crypto v0.55.0
)

require (
	filippo.io/hpke v0.4.0 // indirect
	golang.org/x/sys v0.47.0 // indirect
)
