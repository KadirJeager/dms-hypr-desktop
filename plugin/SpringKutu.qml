import QtQuick
import qs.Common

// Geometriyi DMS'in ortak yay sürücüsüyle taşır; kapalı/azaltılmış harekette anında yerleşir.
Item {
    id: root

    readonly property var yay: Theme.springPreset("defaultSpatial")

    function yerlestir(px, py, w, h, aninda) {
        const degerler = [px, py, w, h];
        const yaylar = [sx, sy, sw, sh];
        for (let i = 0; i < yaylar.length; ++i) {
            if (aninda)
                yaylar[i].snapTo(degerler[i]);
            else
                yaylar[i].retarget(degerler[i]);
        }
    }

    x: sx.value
    y: sy.value
    width: Math.max(0, sw.value)
    height: Math.max(0, sh.value)

    SpringMotion {
        id: sx

        reducedMotion: Theme.reduceMotion
        stiffness: root.yay.stiffness
        damping: root.yay.damping
        mass: root.yay.mass
    }

    SpringMotion {
        id: sy

        reducedMotion: Theme.reduceMotion
        stiffness: root.yay.stiffness
        damping: root.yay.damping
        mass: root.yay.mass
    }

    SpringMotion {
        id: sw

        reducedMotion: Theme.reduceMotion
        stiffness: root.yay.stiffness
        damping: root.yay.damping
        mass: root.yay.mass
    }

    SpringMotion {
        id: sh

        reducedMotion: Theme.reduceMotion
        stiffness: root.yay.stiffness
        damping: root.yay.damping
        mass: root.yay.mass
    }

}
