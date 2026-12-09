// The age version PassVault ships, and the gomobile version that binds it. See "Updating age" in docs/FILE-ENCRYPTION.md.
module passvault/agelib

go 1.26.0

toolchain go1.27.5

require (
	c2sp.org/CCTV/age v0.0.0-20261101064804-b88c4b206254
	filippo.io/age v1.4.0
)

require (
	filippo.io/hpke v0.4.0 // indirect
	golang.org/x/crypto v0.59.0 // indirect
	golang.org/x/mobile v0.0.0-20261202152028-1141fba19917 // indirect
	golang.org/x/mod v0.43.0 // indirect
	golang.org/x/sync v0.25.0 // indirect
	golang.org/x/sys v0.50.0 // indirect
	golang.org/x/tools v0.53.0 // indirect
)

tool (
	golang.org/x/mobile/cmd/gobind
	golang.org/x/mobile/cmd/gomobile
)
