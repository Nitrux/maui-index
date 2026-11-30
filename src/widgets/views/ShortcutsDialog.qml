import QtQuick
import QtQuick.Controls

import org.mauikit.controls as Maui

Maui.InfoDialog
{
    id: control
    padding: 0
    spacing: Maui.Style.space.small
    width: parent ? Math.min(implicitWidth, parent.width - leftMargin - rightMargin) : implicitWidth
    height: parent ? Math.min(implicitHeight, parent.height - topMargin - bottomMargin) : implicitHeight
    Binding
    {
        target: control.contentItem
        property: "rightPadding"
        value: Maui.Style.contentMargins + control.contentItem.effectiveScrollBarWidth
    }
    Binding
    {
        target: control.footer
        property: "padding"
        value: Maui.Style.contentMargins
    }

    title: i18n("Shortcuts")

    Maui.SectionGroup
    {
        template.leftPadding: 0
        leftPadding: 0
        rightPadding: 0
        title: i18n("Navigation")

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("New Tab")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "Ctrl"
                }

                Action
                {
                    text: "T"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("Close Tab")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "Ctrl"
                }

                Action
                {
                    text: "W"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("Path Edit")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "Ctrl"
                }

                Action
                {
                    text: "K"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("Terminal")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "F4"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("Split")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "F3"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("New File")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "Ctrl"
                }

                Action
                {
                    text: "N"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("Preview")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "SpaceBar"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("Show Hidden Files")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "Ctrl"
                }

                Action
                {
                    text: "H"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("Select all")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "Ctrl"
                }

                Action
                {
                    text: "A"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("Select")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "Ctrl"
                }

                Action
                {
                    text: "Shift"
                }

                Action
                {
                    text: "Arrows"
                }
            }
        }

        Maui.FlexSectionItem
        {
            flat: true
            leftPadding: 0
            rightPadding: 0
            label1.text: i18n("Selection Bar")

            Maui.ToolActions
            {
                checkable: false
                autoExclusive: false
                Action
                {
                    text: "Ctrl"
                }

                Action
                {
                    text: i18n("Left-click")
                }
            }
        }
    }
}
