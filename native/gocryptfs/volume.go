// gocryptfs is an encrypted overlay filesystem written in Go.
// See README.md ( https://github.com/rfjakob/gocryptfs/blob/master/README.md )
// and the official website ( https://nuetzlich.net/gocryptfs/ ) for details.
package main

import (
	"C"
	"path/filepath"
	"runtime/debug"
	"strings"
	"sync"
	"syscall"

	"libgocryptfs/v2/internal/configfile"
	"libgocryptfs/v2/internal/contentenc"
	"libgocryptfs/v2/internal/cryptocore"
	"libgocryptfs/v2/internal/fusefrontend"
	"libgocryptfs/v2/internal/nametransform"
	"libgocryptfs/v2/internal/stupidgcm"
	"libgocryptfs/v2/internal/syscallcompat"
)

type Volume struct {
	rootNode       *fusefrontend.RootNode
	contentEnc     *contentenc.ContentEnc
	handlesLock    sync.RWMutex
	fileHandles    map[int]*fusefrontend.File
}

var OpenedVolumes sync.Map

func wipe(d []byte) {
	for i := range d {
		d[i] = 0
	}
	d = nil
}

func registerNewVolume(rootCipherDir string, masterkey []byte, cf *configfile.ConfFile) int {
	frontendArgs := fusefrontend.Args{
		Cipherdir:          strings.Clone(rootCipherDir),
		PlaintextNames:     cf.IsFeatureFlagSet(configfile.FlagPlaintextNames),
		LongNames:          true,
		ConfigCustom:       false,
		NoPrealloc:         false,
		DeterministicNames: !cf.IsFeatureFlagSet(configfile.FlagDirIV),
	}

	cryptoBackend, err := cf.ContentEncryption()
	if err != nil {
		return -1
	}
	if cryptoBackend == cryptocore.BackendXChaCha20Poly1305 && stupidgcm.PreferOpenSSLXchacha20poly1305() {
		cryptoBackend = cryptocore.BackendXChaCha20Poly1305OpenSSL
	} else if cryptoBackend == cryptocore.BackendGoGCM && stupidgcm.PreferOpenSSLAES256GCM() {
		cryptoBackend = cryptocore.BackendOpenSSL
	}
	cCore := cryptocore.New(masterkey, cryptoBackend, cryptoBackend.NonceSize*8, cf.IsFeatureFlagSet(configfile.FlagHKDF))
	cEnc := contentenc.New(cCore, contentenc.DefaultBS)
	nameTransform := nametransform.New(cCore.EMECipher, frontendArgs.LongNames, cf.LongNameMax,
		cf.IsFeatureFlagSet(configfile.FlagRaw64), []string{}, frontendArgs.DeterministicNames)

	newVolume := Volume {
		rootNode:    fusefrontend.NewRootNode(frontendArgs, cEnc, nameTransform),
		contentEnc:  cEnc,
		fileHandles: make(map[int]*fusefrontend.File),
	}

	//find unused volumeID
	volumeID := -1
	c := 0
	for volumeID == -1 {
		_, ok := OpenedVolumes.Load(c)
		if !ok {
			volumeID = c
		}
		c++
	}
	OpenedVolumes.Store(volumeID, &newVolume)
	return volumeID
}

//export gcf_init
func gcf_init(rootCipherDir string, password, givenScryptHash, returnedScryptHashBuff []byte) int {
	defer wipe(password)
	cf, err := configfile.Load(filepath.Join(rootCipherDir, configfile.ConfDefaultName))
	if err != nil {
		return -1
	}
	masterkey, err := cf.GetMasterkey(password, givenScryptHash, returnedScryptHashBuff)
	if err != nil {
		return -2
	}
	debug.FreeOSMemory()
	volumeID := registerNewVolume(rootCipherDir, masterkey, cf)
	wipe(masterkey)
	return volumeID
}

//export gcf_close
func gcf_close(volumeID int) {
	value, ok := OpenedVolumes.Load(volumeID)
	if !ok {
		return
	}
	volume := value.(*Volume)
	volume.contentEnc.Wipe()
	volume.handlesLock.RLock()
	fileHandles := make([]int, 0, len(volume.fileHandles))
	for i := range volume.fileHandles {
		fileHandles = append(fileHandles, i)
	}
	volume.handlesLock.RUnlock()
	for i := range fileHandles {
		gcf_close_file(volumeID, i)
	}
	OpenedVolumes.Delete(volumeID)
}

//export gcf_is_closed
func gcf_is_closed(volumeID int) bool {
	_, ok := OpenedVolumes.Load(volumeID)
	return !ok
}

//export gcf_change_password
func gcf_change_password(rootCipherDir string, oldPassword, givenScryptHash, newPassword, returnedScryptHashBuff []byte) bool {
	success := false
	cf, err := configfile.Load(filepath.Join(rootCipherDir, configfile.ConfDefaultName))
	if err == nil {
		masterkey, err := cf.GetMasterkey(oldPassword, givenScryptHash, nil)
		if err == nil {
			logN := cf.ScryptObject.LogN()
			scryptHash := cf.EncryptKey(masterkey, newPassword, logN, len(returnedScryptHashBuff) > 0)
			wipe(masterkey)
			for i := range scryptHash {
				returnedScryptHashBuff[i] = scryptHash[i]
				scryptHash[i] = 0
			}
			success = cf.WriteFile() == nil
		}
	}
	wipe(newPassword)
	wipe(oldPassword)
	wipe(givenScryptHash)
	return success
}

//export gcf_create_volume
func gcf_create_volume(rootCipherDir string, password []byte, plaintextNames bool, xchacha int8, logN int, creator string, returnedScryptHashBuff []byte) bool {
	var useXChaCha bool
	switch xchacha {
	case 1:
		useXChaCha = true
	case 0:
		useXChaCha = false
	default:
		useXChaCha = !stupidgcm.HasAESGCMHardwareSupport()
	}
	err := configfile.Create(&configfile.CreateArgs{
		Filename:           filepath.Join(rootCipherDir, configfile.ConfDefaultName),
		Password:           password,
		PlaintextNames:     plaintextNames,
		LogN:               logN,
		Creator:            creator,
		AESSIV:             false,
		DeterministicNames: false,
		XChaCha20Poly1305:  useXChaCha,
		LongNameMax:        255,
		Masterkey:          nil,
	}, returnedScryptHashBuff)
	wipe(password)
	if err != nil {
		return false
	}
	if plaintextNames {
		return true
	} else {
		dirfd, err := syscall.Open(rootCipherDir, syscall.O_DIRECTORY|syscallcompat.O_PATH, 0)
		if err != nil {
			return false
		}
		err = nametransform.WriteDirIVAt(dirfd)
		syscall.Close(dirfd)
		return err == nil
	}
}
