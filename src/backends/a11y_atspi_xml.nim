## AT-SPI2 introspection XML for the exported accessible objects.
## Layer 3 (backends): pure constant, no imports.

const AtspiIntrospectionXml* =   """<node>
  <interface name="org.freedesktop.DBus.Introspectable">
    <method name="Introspect"><arg direction="out" type="s"/></method>
  </interface>
  <interface name="org.a11y.atspi.Accessible">
    <method name="GetName"><arg direction="out" type="s"/></method>
    <method name="GetRoleName"><arg direction="out" type="s"/></method>
    <method name="GetDescription"><arg direction="out" type="s"/></method>
    <method name="GetChildCount"><arg direction="out" type="i"/></method>
    <method name="GetChildren"><arg direction="out" type="a(so)"/></method>
    <method name="GetParent"><arg direction="out" type="(so)"/></method>
    <method name="GetIndexInParent"><arg direction="out" type="i"/></method>
    <method name="GetInterfaces"><arg direction="out" type="as"/></method>
  </interface>
  <interface name="org.a11y.atspi.Component">
    <method name="GetExtents"><arg in type="u"/><arg direction="out" type="(iiii)"/></method>
    <method name="GetPosition"><arg in type="u"/><arg direction="out" type="(ii)"/></method>
    <method name="GetSize"><arg direction="out" type="(ii)"/></method>
    <method name="Contains"><arg in type="i"/><arg in type="i"/><arg in type="u"/><arg direction="out" type="b"/></method>
    <method name="GrabFocus"><arg direction="out" type="b"/></method>
  </interface>
  <interface name="org.a11y.atspi.Action">
    <method name="GetActions"><arg direction="out" type="a(sss)"/></method>
    <method name="GetActionName"><arg in type="i"/><arg direction="out" type="s"/></method>
    <method name="DoAction"><arg in type="i"/><arg direction="out" type="b"/></method>
  </interface>
  <interface name="org.a11y.atspi.Application">
    <method name="GetToolkitName"><arg direction="out" type="s"/></method>
    <method name="GetApplicationBusName"><arg direction="out" type="s"/></method>
  </interface>
</node>"""
