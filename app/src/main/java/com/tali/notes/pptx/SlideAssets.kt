package com.tali.notes.pptx

import android.content.Context
import android.graphics.Typeface

/** Points the slide renderer at the app's assets: the shape definitions, the letter widths and the bundled fonts. */
object SlideAssets {
  fun init(context: Context) {
    val assets = context.applicationContext.assets
    ShapeGeometry.source = { assets.open("pptx/presets.xml") }
    Widths.source = { assets.open("pptx/widths.txt") }
    FontBook.loader = { name -> runCatching { Typeface.createFromAsset(assets, "pptx/fonts/$name") }.getOrNull() }
  }
}
