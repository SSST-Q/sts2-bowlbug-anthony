# 盛碗虫（安） · Bowlbug Anthony

《杀戮尖塔 2》外观模组。本模组不声明最低游戏版本；仍需游戏提供兼容的原版盛碗虫资源。

[下载安装包 BowlbugAnthony.zip](../../releases/latest/download/BowlbugAnthony.zip) · [在 Steam 创意工坊订阅](https://steamcommunity.com/sharedfiles/filedetails/?id=3848453998)

- 盛碗虫（石）背上的岩石改为参考图中的襁褓和安东尼；红色虫身、眼睛和四条腿继续使用游戏原贴图。
- 襁褓沿用原版岩石的 `items` 插槽和 `item` 骨骼。原版待机、头槌、受击、眩晕、苏醒及死亡动作沿用游戏自己的动画数据。
- 盛碗虫撞晕后，安东尼换上红温生气的表情；苏醒时最后一下甩头结束，他就会恢复平静。
- 播放原版死亡动画时，襁褓沿碎裂边缘变灰、消散，灰烬从当时衣料所在的位置向上飘散。
- 简体中文显示「盛碗虫（安）」，繁体中文显示「盛碗蟲（安）」。其他盛碗虫、伤害、敌人逻辑和原版音效不变。

![原版死亡动作上叠加的化灰效果](preview/死亡动画.gif)

## 安装与卸载

把安装包中的整个 `BowlbugAnthony` 文件夹解压到游戏的 `mods` 目录，然后重新启动游戏。目录中应有 `BowlbugAnthony.json` 和 `BowlbugAnthony.pck` 两个文件，不需要额外的库。

要卸载，退出游戏后删除 `mods/BowlbugAnthony`。如果使用另一个替换同一怪物场景的模组，请在游戏的模组菜单中只开启其中一个。

## 与特效模组联用

模组保留游戏原版骨骼和图集，在石头的挂点绘制襁褓。「血腥尖塔」和「花之尖塔」都可以在盛碗虫（安）上播放受击和死亡特效。搭配血腥尖塔时，襁褓和虫身仍会沾血，安东尼露在外面的脸和头发不会被血迹盖住。两款特效模组均为可选，分别验证过。

[撞晕红温预览](preview/撞晕红温.png) · [血腥尖塔实机预览：眼球落地和地面血迹](preview/血腥尖塔_眼球落地与血迹.png)

## 从源文件构建

使用 Python 3.10 或更新版本。将下面的路径替换成你的游戏安装目录；脚本读取对应版本的[原版资源](docs/原版资源清单.md)并打包到 `dist`：

```sh
python tools/build_mod.py --game "D:/SteamLibrary/steamapps/common/Slay the Spire 2"
```

仓库包含打包所需的襁褓贴图。如需用同一张参考图重新裁切，安装 `Pillow`、`numpy`、`scipy` 和 `opencv-python-headless`，再运行 `python tools/make_cargo_art.py --reference /path/to/reference.png`。完整参考图未随项目发布。

红温贴图使用完整的襁褓参考图。若持有原图并需要重新处理，可安装 `Pillow`、`numpy` 和 `scipy`，运行 `python tools/make_angry_art.py --reference /path/to/angry_reference.png`。
