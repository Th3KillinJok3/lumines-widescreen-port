/*
 * Copyright 2012 Kulikov Dmitriy
 * Copyright 2017-2018 Nikita Shakarun
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package javax.microedition.lcdui;

import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Matrix;
import android.graphics.Rect;

import java.io.IOException;
import java.io.InputStream;

import javax.microedition.lcdui.game.Sprite;
import javax.microedition.shell.AppClassLoader;

import ru.playsoftware.j2meloader.util.PNGUtils;

public class Image {
	private Bitmap bitmap;
	private Bitmap wideBitmap;
	private boolean presentationBuffer;
	private Graphics graphics;
	private final Rect bounds;
	private boolean isBlackWhiteAlpha;

	public Image(Bitmap bitmap) {
		if (bitmap == null) {
			throw new NullPointerException();
		}
		this.bitmap = bitmap;
		bounds = new Rect(0, 0, bitmap.getWidth(), bitmap.getHeight());
	}

	public Bitmap getBitmap() {
		return bitmap;
	}

	public static Image createImage(int width, int height) {
		return createImage(width, height, Color.WHITE);
	}

	public static Image createImage(int width, int height, int argb) {
		Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
		if (argb != 0) bitmap.eraseColor(argb);
		return new Image(bitmap);
	}

	public static Image createImage(String resname) throws IOException {
		Bitmap b;
		try (InputStream stream = AppClassLoader.getResourceAsStream(null, resname)) {
			if (stream == null) {
				throw new IOException("Can't read image: " + resname);
			}
			b = PNGUtils.getFixedBitmap(stream);
		}
		if (b == null) {
			throw new IOException("Can't decode image: " + resname);
		}
		Image image = new Image(b);
		loadWideBackground(image, resname);
		return image;
	}

	/**
	 * Load the reconstructed widescreen variant stored beside the original as
	 * "/w&lt;name&gt;" (for example "/wa1"). It is pre-scaled to the virtual canvas so
	 * drawing it every frame stays cheap and undistorted.
	 *
	 * Only full-screen backgrounds are considered (see the size check), so a
	 * game does not pay a resource lookup for every sprite it loads, and the
	 * converter can add wide variants for any game without a hardcoded list.
	 */
	private static void loadWideBackground(Image image, String resname) {
		if (image.getWidth() < 200 || image.getHeight() < 200) {
			return;
		}
		String name = resname.startsWith("/") ? resname.substring(1) : resname;
		int slash = name.lastIndexOf('/');
		String wideName = slash < 0
				? "w" + name
				: name.substring(0, slash + 1) + "w" + name.substring(slash + 1);
		try (InputStream stream = AppClassLoader.getResourceAsStream(null, "/" + wideName)) {
			if (stream == null) {
				return;
			}
			Bitmap wide = PNGUtils.getFixedBitmap(stream);
			if (wide == null) {
				return;
			}
			int tw = Graphics.sVirtW;
			int th = Graphics.sVirtH;
			if (tw > 0 && th > 0) {
				// Cover the canvas without distortion: center-crop the 16:9 art
				// to the canvas aspect, then scale it to the virtual size.
				int cw = wide.getWidth();
				int ch = wide.getHeight();
				float targetAspect = (float) tw / th;
				float artAspect = (float) cw / ch;
				if (artAspect > targetAspect) {
					int nw = Math.max(1, Math.round(ch * targetAspect));
					wide = Bitmap.createBitmap(wide, (cw - nw) / 2, 0, nw, ch);
				} else if (artAspect < targetAspect) {
					int nh = Math.max(1, Math.round(cw / targetAspect));
					wide = Bitmap.createBitmap(wide, 0, (ch - nh) / 2, cw, nh);
				}
				if (wide.getWidth() != tw || wide.getHeight() != th) {
					wide = Bitmap.createScaledBitmap(wide, tw, th, true);
				}
			}
			image.wideBitmap = wide;
		} catch (Exception e) {
			// Wide art is optional; fall back to the original asset.
		}
	}

	public boolean hasWideBitmap() {
		return wideBitmap != null;
	}

	public Bitmap getWideBitmap() {
		return wideBitmap;
	}

	/**
	 * Marks a loader-owned buffer that is presented 1:1. The widescreen
	 * centering offset must never be applied to these, or the composed frame
	 * would be shifted a second time when it is copied to the screen.
	 */
	void setPresentationBuffer(boolean presentationBuffer) {
		this.presentationBuffer = presentationBuffer;
	}

	boolean isPresentationBuffer() {
		return presentationBuffer;
	}

	public static Image createImage(InputStream stream) throws IOException {
		Bitmap b = PNGUtils.getFixedBitmap(stream);
		if (b == null) {
			throw new IOException("Can't decode image");
		}
		return new Image(b);
	}

	public static Image createImage(byte[] imageData, int imageOffset, int imageLength) {
		Bitmap b = PNGUtils.getFixedBitmap(imageData, imageOffset, imageLength);
		if (b == null) {
			throw new IllegalArgumentException("Can't decode image");
		}
		return new Image(b);
	}

	public static Image createImage(Image image, int x, int y, int width, int height, int transform) {
		Matrix m = transform == 0 ? null : Sprite.transformMatrix(transform, width / 2.0f, height / 2.0f);
		return new Image(Bitmap.createBitmap(image.bitmap, x, y, width, height, m, false));
	}

	public static Image createImage(Image source) {
		if (source.isMutable())
			return new Image(Bitmap.createBitmap(source.bitmap));
		return source;
	}

	public static Image createRGBImage(int[] rgb, int width, int height, boolean processAlpha) {
		if (!processAlpha) {
			final int length = width * height;
			int[] tmp = new int[length];
			for (int i = 0; i < length; i++) {
				tmp[i] = rgb[i] | 0xFF000000;
			}
			rgb = tmp;
		}
		return new Image(Bitmap.createBitmap(rgb, width, height, Bitmap.Config.ARGB_8888));
	}

	public Graphics getGraphics() {
		return new Graphics(this);
	}

	public boolean isMutable() {
		return bitmap.isMutable();
	}

	public int getWidth() {
		return bounds.right;
	}

	public int getHeight() {
		return bounds.bottom;
	}

	public void getRGB(int[] rgbData, int offset, int scanlength, int x, int y, int width, int height) {
		bitmap.getPixels(rgbData, offset, scanlength, x, y, width, height);
	}

	void copyTo(Image dst) {
		dst.getSingleGraphics().getCanvas().drawBitmap(bitmap, bounds, bounds, null);
	}

	void copyTo(Image dst, int x, int y) {
		Rect r = new Rect(x, y, x + bounds.right, y + bounds.bottom);
		dst.getSingleGraphics().getCanvas().drawBitmap(bitmap, bounds, r, null);
	}

	public Graphics getSingleGraphics() {
		if (graphics == null) {
			graphics = getGraphics();
		}
		return graphics;
	}

	void setSize(int width, int height) {
		if (width > bitmap.getWidth() || height > bitmap.getHeight()) {
			Bitmap b = bitmap;
			bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
			bounds.right = width;
			bounds.bottom = height;
			if (graphics != null) {
				graphics.reset(0, 0, width, height);
				graphics.getCanvas().drawBitmap(b, 0, 0, null);
			}
		} else {
			bounds.right = width;
			bounds.bottom = height;
			if (graphics != null) {
				graphics.reset(0, 0, width, height);
			}
		}
	}

	public Rect getBounds() {
		return bounds;
	}

	public boolean isBlackWhiteAlpha() {
		return isBlackWhiteAlpha;
	}

	public void setBlackWhiteAlpha(boolean blackWhiteAlpha) {
		isBlackWhiteAlpha = blackWhiteAlpha;
	}
}
