package com.cuelab.store;

/** The one ad of ours that may be opening or on screen, and the numbers given to attempts. An attempt frees the slot
 *  only while it still holds it, so a late or repeated end of an older attempt never frees a newer ad. The game may
 *  release an attempt it settled as lost (the plugin still called it showing although the game had the screen back,
 *  recheck 26 Dec §1): only that attempt, only while it holds the slot. Plain Java (no Android), tested on any JDK:
 *  src/test/java/.../AdSlotCheck.java. */
final class AdSlot {
    private AdAttempt current;
    private int seq;

    /** A new numbered attempt holding the slot, or null while another holds it (nothing is numbered then). */
    synchronized AdAttempt start(String kind) {
        if (current != null) return null;
        current = new AdAttempt(++seq, kind);
        return current;
    }

    /** The number of the last attempt started (0 before any). */
    synchronized int lastSeq() {
        return seq;
    }

    synchronized boolean busy() {
        return current != null;
    }

    /** The attempt's own end: frees the slot when it still holds it. False when it no longer did (released earlier). */
    synchronized boolean end(AdAttempt at) {
        if (at == null || current != at) return false;
        current = null;
        return true;
    }

    /** The game settled attempt n as lost: frees the slot only when n still holds it. Its later reports are still told
     *  (the game pays a late reward once and ignores a late close); its later end frees nothing. */
    synchronized boolean release(int n) {
        if (current == null || current.seq != n) return false;
        current = null;
        return true;
    }
}
