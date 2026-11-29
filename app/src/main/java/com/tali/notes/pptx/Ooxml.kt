package com.tali.notes.pptx

import java.io.ByteArrayInputStream
import java.io.File
import java.util.zip.ZipFile
import javax.xml.parsers.DocumentBuilderFactory
import org.w3c.dom.Element
import org.w3c.dom.Node

/**
 * The parts of an Office file (a zip of XML parts, each with its own relationships). Elements are
 * matched by their local name, so it doesn't matter which prefix a file gives a namespace.
 */
class OfficePackage(file: File) : AutoCloseable {
  private val zip = ZipFile(file)
  private val xmlCache = HashMap<String, Element?>()
  private val relsCache = HashMap<String, Map<String, Rel>>()

  data class Rel(val id: String, val type: String, val target: String, val external: Boolean)

  fun has(path: String): Boolean = zip.getEntry(path) != null

  fun bytes(path: String): ByteArray? = zip.getEntry(path)?.let { e -> zip.getInputStream(e).use { it.readBytes() } }

  fun xml(path: String): Element? = xmlCache.getOrPut(path) { bytes(path)?.let(::parseXml) }

  /** The relationships of [part], their targets as paths inside the package. */
  fun rels(part: String): Map<String, Rel> =
    relsCache.getOrPut(part) {
      val dir = part.substringBeforeLast('/', "")
      val relsPath = (if (dir.isEmpty()) "" else "$dir/") + "_rels/" + part.substringAfterLast('/') + ".rels"
      val root = xml(relsPath) ?: return@getOrPut emptyMap()
      root.children("Relationship").associate { r ->
        val id = r.attr("Id").orEmpty()
        val external = r.attr("TargetMode") == "External"
        val target = r.attr("Target").orEmpty()
        id to Rel(id, r.attr("Type").orEmpty(), if (external) target else resolve(dir, target), external)
      }
    }

  /** The first relationship of [part] whose type ends with [typeEnd]. */
  fun relOfType(part: String, typeEnd: String): Rel? = rels(part).values.firstOrNull { it.type.endsWith(typeEnd) }

  override fun close() = zip.close()

  companion object {
    fun resolve(dir: String, target: String): String {
      if (target.startsWith("/")) return target.trimStart('/')
      val parts = (if (dir.isEmpty()) emptyList() else dir.split('/')).toMutableList()
      for (p in target.split('/')) {
        when (p) {
          "", "." -> {}
          ".." -> if (parts.isNotEmpty()) parts.removeAt(parts.lastIndex)
          else -> parts += p
        }
      }
      return parts.joinToString("/")
    }

    fun parseXml(bytes: ByteArray): Element? =
      runCatching {
          val f = DocumentBuilderFactory.newInstance()
          f.isNamespaceAware = true
          // Files from anywhere: no doctypes, no outside entities.
          runCatching { f.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true) }
          runCatching { f.setFeature("http://xml.org/sax/features/external-general-entities", false) }
          runCatching { f.setFeature("http://xml.org/sax/features/external-parameter-entities", false) }
          runCatching { f.isExpandEntityReferences = false }
          f.newDocumentBuilder().parse(ByteArrayInputStream(bytes)).documentElement
        }
        .getOrNull()
  }
}

/** An element's or attribute's name without its prefix. */
val Node.local: String
  get() = localName ?: nodeName.substringAfter(':')

fun Element.kids(): List<Element> {
  val out = ArrayList<Element>()
  var n = firstChild
  while (n != null) {
    if (n is Element) out += n
    n = n.nextSibling
  }
  return out
}

fun Element.child(name: String): Element? {
  var n = firstChild
  while (n != null) {
    if (n is Element && n.local == name) return n
    n = n.nextSibling
  }
  return null
}

fun Element.children(name: String): List<Element> = kids().filter { it.local == name }

/** Follows a chain of child names. */
fun Element.at(vararg names: String): Element? {
  var e: Element? = this
  for (n in names) e = e?.child(n) ?: return null
  return e
}

/** An attribute by its local name (any prefix). */
fun Element.attr(name: String): String? {
  if (hasAttribute(name)) return getAttribute(name)
  val a = attributes
  for (i in 0 until a.length) {
    val n = a.item(i)
    if (n.local == name) return n.nodeValue
  }
  return null
}

/** A relationship attribute (r:id, r:embed…), which may share its local name with a plain one. */
fun Element.rel(name: String): String? {
  val a = attributes
  for (i in 0 until a.length) {
    val n = a.item(i)
    if (n.local == name && n.namespaceURI?.contains("relationships") == true) return n.nodeValue
  }
  return null
}

fun Element.int(name: String): Int? = attr(name)?.trim()?.toLongOrNull()?.toInt()

fun Element.long(name: String): Long? = attr(name)?.trim()?.toLongOrNull()

fun Element.flag(name: String): Boolean? =
  when (attr(name)?.trim()) {
    "1", "true", "on" -> true
    "0", "false", "off" -> false
    else -> null
  }

/** All the text inside, joined. */
val Element.text: String
  get() = textContent.orEmpty()

/** For mc:AlternateContent: the fallback's content (what any reader can draw), else the first choice. */
fun Element.resolvedKids(): List<Element> =
  kids().flatMap { k ->
    if (k.local == "AlternateContent") {
      val pick = k.child("Fallback")?.takeIf { it.kids().isNotEmpty() } ?: k.child("Choice")
      pick?.resolvedKids().orEmpty()
    } else listOf(k)
  }
