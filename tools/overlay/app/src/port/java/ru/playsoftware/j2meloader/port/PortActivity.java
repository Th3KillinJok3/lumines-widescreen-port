/*
 * Bootstrap activity for a single-game port APK.
 *
 * On first launch it unpacks the bundled MIDlet jar from assets, converts it to
 * DEX (same pipeline the J2ME Loader installer uses), writes a baked display
 * profile for the target device and then launches MicroActivity directly, so the
 * user never sees the loader UI.
 *
 * Everything game-specific lives in assets/port.properties and assets/game.jar,
 * so the same APK code can be reused for every port.
 */

package ru.playsoftware.j2meloader.port;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.util.Log;
import android.util.SparseIntArray;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.InputDevice;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ProgressBar;
import android.widget.TextView;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.Properties;

import javax.microedition.shell.MicroActivity;

import androidx.preference.PreferenceManager;

import ru.playsoftware.j2meloader.config.Config;
import ru.playsoftware.j2meloader.config.ProfileModel;
import ru.playsoftware.j2meloader.config.ProfilesManager;
import ru.playsoftware.j2meloader.util.Constants;
import ru.playsoftware.j2meloader.util.FileUtils;
import ru.playsoftware.j2meloader.util.IOUtils;
import ru.playsoftware.j2meloader.util.ZipUtils;
import ru.woesss.j2me.jar.Descriptor;

public class PortActivity extends Activity {
	private static final String TAG = "PortActivity";

	private static final String ASSET_JAR = "game.jar";
	private static final String ASSET_PROPS = "port.properties";

	/**
	 * Gamepad buttons as reported by handheld Android consoles (TrimUI Smart Pro,
	 * Retroid, Ayn, ...). J2ME Loader only maps the d-pad by default, so without
	 * this the device would have no fire/soft keys at all.
	 */
	private static final int[][] GAMEPAD_MAP = {
			{96 /* BUTTON_A */, -5 /* KEY_FIRE: confirm in menus, rotate in game */},
			{100 /* BUTTON_Y */, 53 /* KEY_NUM5: alternate rotate */},
			{99 /* BUTTON_X */, -6 /* KEY_SOFT_LEFT: select / pause */},
			{97 /* BUTTON_B */, -7 /* KEY_SOFT_RIGHT: back */},
			{108 /* BUTTON_START */, -6 /* KEY_SOFT_LEFT */},
			{109 /* BUTTON_SELECT */, -7 /* KEY_SOFT_RIGHT */},
			{102 /* BUTTON_L1 */, -6 /* KEY_SOFT_LEFT */},
			{103 /* BUTTON_R1 */, -7 /* KEY_SOFT_RIGHT */},
			{23 /* DPAD_CENTER */, -5 /* KEY_FIRE */},
	};

	private Properties props;
	private String appDirName;
	private String title;
	private TextView statusView;

	@Override
	protected void onCreate(Bundle savedInstanceState) {
		setTheme(android.R.style.Theme_DeviceDefault_NoActionBar_Fullscreen);
		super.onCreate(savedInstanceState);

		props = loadProperties();
		appDirName = props.getProperty("dir", "Game");
		title = props.getProperty("title", appDirName);

		// Keep all port data private to the app: no storage permission, no
		// shared-storage/FUSE quirks and nothing left behind after uninstall.
		// Must run before Config is touched for the first time in this process.
		configureStorage();

		FrameLayout root = new FrameLayout(this);
		root.setBackgroundColor(Color.BLACK);

		ProgressBar progress = new ProgressBar(this);
		FrameLayout.LayoutParams progressParams = new FrameLayout.LayoutParams(
				ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
		progressParams.gravity = Gravity.CENTER;
		root.addView(progress, progressParams);

		statusView = new TextView(this);
		statusView.setTextColor(Color.WHITE);
		statusView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
		statusView.setText("Preparing " + title + "\u2026");
		FrameLayout.LayoutParams textParams = new FrameLayout.LayoutParams(
				ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
		textParams.gravity = Gravity.CENTER;
		textParams.topMargin = (int) (48 * getResources().getDisplayMetrics().density);
		root.addView(statusView, textParams);

		setContentView(root);

		new Thread(() -> {
			try {
				File appDir = ensureInstalled();
				ensureProfile();
				runOnUiThread(() -> launch(appDir));
			} catch (Throwable t) {
				Log.e(TAG, "Port bootstrap failed", t);
				runOnUiThread(() -> {
					if (isFinishing()) return;
					statusView.setText("Failed to prepare game:\n" + t);
				});
			}
		}, "port-bootstrap").start();
	}

	private File ensureInstalled() throws Exception {
		File appsDir = new File(Config.getAppDir());
		File appDir = new File(appsDir, appDirName);
		File dexFile = new File(appDir, Config.MIDLET_DEX_FILE);
		if (dexFile.isFile()) {
			return appDir;
		}
		if (!appsDir.isDirectory() && !appsDir.mkdirs()) {
			throw new IOException("Can't create " + appsDir);
		}

		File tmpDir = new File(appsDir, ".tmp");
		FileUtils.deleteDirectory(tmpDir);
		if (!tmpDir.mkdirs()) {
			throw new IOException("Can't create " + tmpDir);
		}

		File jar = new File(getCacheDir(), ASSET_JAR);
		copyAsset(ASSET_JAR, jar);

		try {
			com.android.dx.command.dexer.Main.main(new String[]{
					"--no-optimize", "--core-library",
					"--output=" + tmpDir + Config.MIDLET_DEX_FILE,
					jar.getAbsolutePath()});
		} catch (Throwable e) {
			throw new IOException("Dexing failed", e);
		}

		FileUtils.copyFileUsingChannel(jar, new File(tmpDir, Config.MIDLET_RES_FILE));

		Descriptor descriptor = readDescriptor(jar);
		descriptor.writeTo(new File(tmpDir, Config.MIDLET_MANIFEST_FILE));

		try {
			String icon = descriptor.getIcon();
			if (icon != null) {
				ZipUtils.unzipEntry(new File(tmpDir, Config.MIDLET_RES_FILE), icon,
						new File(tmpDir, Config.MIDLET_ICON_FILE));
			}
		} catch (Exception e) {
			Log.w(TAG, "Can't extract MIDlet icon", e);
		}

		FileUtils.deleteDirectory(appDir);
		if (!tmpDir.renameTo(appDir)) {
			throw new IOException("Can't move " + tmpDir + " to " + appDir);
		}
		//noinspection ResultOfMethodCallIgnored
		jar.delete();
		return appDir;
	}

	private static Descriptor readDescriptor(File jar) throws IOException {
		try (java.util.jar.JarFile jarFile = new java.util.jar.JarFile(jar)) {
			java.util.zip.ZipEntry entry = jarFile.getEntry(java.util.jar.JarFile.MANIFEST_NAME);
			if (entry == null) {
				throw new IOException("JAR has no " + java.util.jar.JarFile.MANIFEST_NAME);
			}
			try (InputStream in = jarFile.getInputStream(entry)) {
				return new Descriptor(new String(IOUtils.toByteArray(in), "UTF-8"), false);
			}
		}
	}

	private void ensureProfile() {
		File dir = new File(Config.getConfigsDir(), appDirName);
		// The profile is part of the port (display size, scaling, gamepad keys),
		// so refresh it on every cold start instead of keeping stale values.
		if (!dir.isDirectory() && !dir.mkdirs()) {
			Log.w(TAG, "Can't create profile dir " + dir);
			return;
		}

		int gameW = getInt("width", 240);
		int gameH = getInt("height", 320);

		String scaleMode = props.getProperty("scale", "fit").trim().toLowerCase();
		boolean responsive = "fill".equals(scaleMode) || "responsive".equals(scaleMode);
		int virtW = gameW, virtH = gameH;
		if (responsive) {
			android.util.DisplayMetrics dm = getResources().getDisplayMetrics();
			int sw = dm.widthPixels, sh = dm.heightPixels;
			if (sw > 0 && sh > 0) {
				float da = (float) sw / sh;
				int w = Math.round(gameH * da), h = gameH;
				if (w < gameW) { w = gameW; h = Math.round(gameW / da); }
				float da2 = (float) sh / sw;
				int w2 = Math.round(gameH * da2), h2 = gameH;
				if (w2 < gameW) { w2 = gameW; h2 = Math.round(gameW / da2); }
				if ((long) w2 * h2 > (long) w * h) { w = w2; h = h2; }
				virtW = w; virtH = h;
			}
		}
		ProfileModel params = new ProfileModel(dir);
		params.screenWidth = virtW;
		params.screenHeight = virtH;
		if (responsive) { params.nativeScreenWidth = gameW; params.nativeScreenHeight = gameH; }
		params.orientation = getOrientation();
		params.screenGravity = getGravity();
		params.screenScaleType = responsive ? 2 : getScaleType();
		boolean fill = params.screenScaleType == 2;
		params.screenScaleToFit = true;
		params.screenKeepAspectRatio = !fill;
		params.screenScaleRatio = 100;
		params.screenFilter = resolveFilter(virtW, virtH);
		params.screenBackgroundColor = 0xFF000000;
		params.forceFullscreen = true;
		params.showKeyboard = isKeyboardEnabled();
		params.touchInput = false;
		if (Boolean.parseBoolean(props.getProperty("gamepad", "true"))) {
			SparseIntArray mapping = new SparseIntArray();
			for (int[] pair : GAMEPAD_MAP) {
				mapping.put(pair[0], pair[1]);
			}
			params.keyMappings = mapping;
		}
		ProfilesManager.saveConfig(params);
		File written = new File(dir, Config.MIDLET_CONFIG_FILE);
		if (!written.isFile() || written.length() == 0) {
			throw new IllegalStateException("Can't write profile " + written);
		}
	}

	private void configureStorage() {
		File root = new File(getFilesDir(), "J2ME-Loader");
		if (!root.isDirectory() && !root.mkdirs()) {
			Log.w(TAG, "Can't create " + root);
		}
		PreferenceManager.getDefaultSharedPreferences(this)
				.edit()
				.putString(Constants.PREF_EMULATOR_DIR, root.getAbsolutePath())
				.commit();
	}

	/**
	 * Pick linear filtering based on how the game scales on this screen.
	 * Integer multiples (2x, 3x, ...) look crisp without filtering; non-integer
	 * scales (2.25x on the TSP, 4.5x on many phones) look better smoothed.
	 *
	 * port.properties: filter=auto|on|off (default auto).
	 */
	private boolean resolveFilter(int gameW, int gameH) {
		String value = props.getProperty("filter", "auto").trim().toLowerCase();
		if ("on".equals(value) || "true".equals(value)) {
			return true;
		}
		if ("off".equals(value) || "false".equals(value)) {
			return false;
		}
		android.util.DisplayMetrics dm = getResources().getDisplayMetrics();
		// Use the current display orientation. Canvas.updateSize fits the game
		// rect (gameW x gameH) inside the display (widthPixels x heightPixels).
		float scale = Math.min((float) dm.widthPixels / gameW, (float) dm.heightPixels / gameH);
		if (scale < 1.0f) {
			// Downscaling: filtering avoids shimmer.
			return true;
		}
		float nearest = Math.round(scale);
		return Math.abs(scale - nearest) > 0.01f;
	}

	private boolean isKeyboardEnabled() {
		switch (props.getProperty("keyboard", "auto").trim().toLowerCase()) {
			case "on":
			case "true":
				return true;
			case "off":
			case "false":
				return false;
			default:
				// Phones have no buttons at all, so give them a keypad overlay.
				// Handhelds (TrimUI, Retroid, ...) report a gamepad and use it.
				return !hasGamepad();
		}
	}

	private static boolean hasGamepad() {
		for (int id : InputDevice.getDeviceIds()) {
			InputDevice device = InputDevice.getDevice(id);
			if (device == null) {
				continue;
			}
			int sources = device.getSources();
			if ((sources & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD
					|| (sources & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK) {
				return true;
			}
		}
		return false;
	}

	private Properties loadProperties() {
		Properties p = new Properties();
		try (InputStream in = getAssets().open(ASSET_PROPS)) {
			p.load(in);
		} catch (IOException e) {
			Log.w(TAG, "No " + ASSET_PROPS + ", using defaults", e);
		}
		return p;
	}

	private int getInt(String key, int fallback) {
		try {
			return Integer.parseInt(props.getProperty(key, String.valueOf(fallback)).trim());
		} catch (NumberFormatException e) {
			return fallback;
		}
	}

	/** 0 - default, 1 - auto, 2 - portrait, 3 - landscape. */
	private int getOrientation() {
		switch (props.getProperty("orientation", "auto").trim().toLowerCase()) {
			case "portrait":
				return 2;
			case "landscape":
				return 3;
			default:
				return 1;
		}
	}

	/** 0 - left, 1 - top, 2 - center, 3 - right, 4 - bottom. */
	private int getGravity() {
		switch (props.getProperty("gravity", "center").trim().toLowerCase()) {
			case "left":
				return 0;
			case "top":
				return 1;
			case "right":
				return 3;
			case "bottom":
				return 4;
			default:
				return 2;
		}
	}

	/** 0 - none, 1 - fit (keep aspect), 2 - fill. */
	private int getScaleType() {
		switch (props.getProperty("scale", "fit").trim().toLowerCase()) {
			case "none":
				return 0;
			case "fill":
				return 2;
			default:
				return 1;
		}
	}

	private void launch(File appDir) {
		Intent intent = new Intent(this, MicroActivity.class);
		intent.setData(Uri.parse(appDir.getAbsolutePath()));
		intent.putExtra("midletName", title);
		startActivity(intent);
		finish();
	}

	private void copyAsset(String name, File dst) throws IOException {
		try (InputStream in = getAssets().open(name);
			 OutputStream out = new FileOutputStream(dst)) {
			byte[] buffer = new byte[8192];
			int read;
			while ((read = in.read(buffer)) > 0) {
				out.write(buffer, 0, read);
			}
		}
	}
}
