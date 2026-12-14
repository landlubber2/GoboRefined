GoboRefined Android test kit 3: Android (Waydroid) on screen 8, F-Droid, your apps
=================================================================================

What it is: Android (LineageOS 20, plain, no Google) in a container (Waydroid), shown full screen on its
own screen (virtual terminal 8) next to your normal desktop (screen 7). Kit 3 adds:
  - F-Droid (the free-software app store) is downloaded at the first start, its signature checked, and
    installed into Android by itself as soon as Android is ready
  - managing Android apps from the desktop: sudo ./kit apps list | install | uninstall
  - the camera: only a webcam Android can really use is given to Android ("kit status" says which, or why
    none); --camera gives every camera device as before (to try), --no-camera none
Everything from kit 2.1 stays (one monitor on screen 8, --output, --window, the flicker switches, kit report).

Nothing is installed: everything stays in /Data/Lab/android-kit (the Android image, Android's data, the
kept F-Droid file). Nothing goes into /Programs or /System, nothing starts at boot. While Android runs there
is one extra firewall chain (GOBO_ANDROID: Android may go out to the internet, nothing comes in); "stop"
removes it, a reboot also does. Log and status files are in /run/gobo-android and /run/gobo-cage-test.

1. Install

   a. You have kit 2 or 2.1 in /Data/Lab/android-kit (keeps the Android image and Android's data):

     sha256sum -c android-kit-stage3.tgz.sha256
     sudo /Data/Lab/android-kit/kit stop
     sudo tar xzf android-kit-stage3.tgz -C /Data/Lab
     cd /Data/Lab/android-kit
     cat VERSION                          (says "kit 3")

   b. No kit yet (or you want a clean one):

     sha256sum -c android-kit-stage3.tgz.sha256
     sudo mkdir -p /Data/Lab
     sudo tar xzf android-kit-stage3.tgz -C /Data/Lab
     cd /Data/Lab/android-kit

   (Kit 2.2: the gobo-cage-helper-2.2 you copied by hand is part of kit 3; nothing to copy.)

2. Which graphics card and which monitors will it use?

     sudo ./kit gpu
     sudo ./kit outputs

   ThinkPad (and Dell): driver=i915 mode=hw (the Intel chip, NOT the NVIDIA one). The card number
   (card0/card1) can change between boots: only the driver matters.
   PC: driver=nouveau mode=hw-nouveau.

3. Start:

     sudo ./kit start          (ThinkPad: sudo ./kit start gpu is the same; PC: see 3c)

   The FIRST start of a clean kit downloads the Android image (about 1 GB, progress shown, sha256 checked)
   into /Data/Lab/android-kit/images. Needs about 4 GB free in /Data. (Already on the other machine? Copy
   its images folder and use: sudo ./kit start --images /path/to/images)

   The first start of kit 3 also downloads F-Droid 2.0.3 from f-droid.org (12 MB, progress shown) and
   checks it: its APK signature must verify and its signing certificate must be F-Droid's published one
   (SHA-256 43:23:8d:51:2c:1e:5e:b2:d6:56:9f:4a:3a:fb:f5:52:34:18:b8:2e:0a:3e:d1:55:27:70:ab:b9:a9:c9:cc:ab).
   If you are offline, or the check fails, it says so clearly, installs nothing, and Android starts without
   F-Droid (later: sudo ./kit fdroid install). The checked file is kept in var/fdroid, so installing it
   again needs no internet. F-Droid is installed as soon as Android has finished starting (a minute or
   two; "sudo ./kit status" shows "fdroid=installed"). If you remove F-Droid in Android, the kit does not
   put it back by itself: sudo ./kit fdroid install.

   Then the screen switches to screen 8. Back to the desktop: Ctrl+Alt+F7. To Android again: Ctrl+Alt+F8.
   Screen 8 uses ONE monitor (the built-in one, or: sudo ./kit start --output DP-3). Window mode (Android
   as a window on one monitor of the desktop): sudo ./kit start --window DP-3 (or --window 0,0,1280,800).

   3c. PC: compare "sudo ./kit start gpu" and "sudo ./kit start sw" (stop in between).

4. Your Android apps

   In Android: open F-Droid (its first start fetches the app list, a minute), search an app, tap Install;
   Android asks "Do you want to install this app?": tap Install. (The kit has allowed F-Droid to install
   apps, so Android does not send you to its settings first; it still asks before every app.)

   From the desktop (a terminal):
     sudo ./kit apps list                          the apps you installed (package, name, version)
     sudo ./kit apps install ~/Downloads/app.apk   install an .apk file you have (read as you)
     sudo ./kit apps install org.example.app       shows that app in F-Droid on screen 8: tap Install there
     sudo ./kit apps uninstall org.example.app     remove an app you installed (system apps cannot be removed)
   Android must be running for these.

   (Settings > Installed apps with the "Android" apps is built and tested in the lab, but it is not in your
   installed Settings yet: it comes with the 0.13.1 update.)

5. What to check (please note the answers for each machine)

   a. F-Droid appears in Android by itself after the first start ("sudo ./kit status": fdroid=installed).
      Open it; does it fetch the app list?
   b. Install the F-Droid apps you actually want. For each one note: does it install? does it open? does
      anything misbehave? Especially:
        - keyboard input: typing (Polish letters too) in the app's text fields; does an on-screen keyboard
          pop up over the app (it should not be needed with a real keyboard)?
        - file picker: an app that opens or saves a file (e.g. a text editor): does Android's file picker
          open, can you pick a file?
        - notifications: an app that shows a notification: does it show in Android's top bar (pull it
          down)? (They do not pop up on the Linux desktop in this kit.)
   c. Uninstall one app: sudo ./kit apps uninstall <package> (the package is in "sudo ./kit apps list"), or
      in Android (long press the app > App info > Uninstall).
   d. Install one .apk file from the desktop: sudo ./kit apps install ~/Downloads/<file>.apk
   e. The camera (ThinkPad; also the PC if it has a webcam):
        sudo ./kit start                 then: sudo ./kit status | grep camera
      It says which camera Android got ("camera: /dev/video0 (...a frame of N bytes arrived)") or why none
      ("camera: none (...)"). Open the Camera app on screen 8: is the picture there, black, or flickering?
      (With "sw" graphics the kit gives Android no camera: in the lab, software mode cannot make the camera
      picture's buffers, so the preview stays black, as you saw; "--camera" tries anyway.)
      Then, to compare: sudo ./kit stop; sudo ./kit start --camera   (every camera device, as kit 2.1 did)
      After each try: sudo ./kit report  (it now has the webcam's formats and Android's camera log lines;
      please send the file).
   f. Everything from kit 2.1 still works: F7/F8, sound, network, one monitor on screen 8.

6. When something fails:

     sudo ./kit report

   writes ONE file in your Documents folder: android-kit-report-<date>.txt (yours, not root's): the kit's status,
   graphics card, monitors, the options of the last start, the last lines of every log (Cage, Android's
   container, Waydroid, LXC, seatd), the webcams and Android's camera log, F-Droid's install log, your app
   list, the kernel's graphics messages and xrandr. Nothing else (no passwords, no other files).

7. Stop:

     sudo ./kit stop

   You are back on the desktop. "sudo ./kit status" should say service=no, container=STOPPED,
   firewall=off. Ctrl+Alt+F8 then shows "Android is not running".

8. Remove the kit completely (the Android image, all Android data and apps with it):

     sudo ./kit stop
     cd /
     sudo rm -rf --one-file-system /Data/Lab/android-kit /run/gobo-android /run/gobo-cage-test

Other commands: sudo ./kit status (what runs), sudo ./kit log (the last log lines), sudo ./kit fdroid check
(is the kept F-Droid file intact), sudo ./kit cage-test start|stop (stage 1's test screen, without Android).
Kit 2.1's flicker switches still work: --gralloc minigbm_gbm_mesa, --no-modifiers (gpu mode).
