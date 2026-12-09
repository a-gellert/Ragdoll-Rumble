embedded_components {
  id: "model"
  type: "model"
  data: "mesh: \"/builtins/assets/gltf/cube.gltf\"\nname: \"dummy\"\nmaterials {\n  name: \"default\"\n  material: \"/assets/materials/prop.material\"\n  textures {\n    sampler: \"tex0\"\n    texture: \"/assets/textures/purple.png\"\n  }\n}\n"
}
embedded_components {
  id: "co"
  type: "collisionobject"
  data: "collision_shape: \"\"\ntype: COLLISION_OBJECT_TYPE_DYNAMIC\nmass: 2.0\nfriction: 0.8\nrestitution: 0.0\ngroup: \"prop\"\nmask: \"ground\"\nmask: \"puppet\"\nembedded_collision_shape {\n  shapes {\n    shape_type: TYPE_BOX\n    position { x: 0.0 y: 0.0 z: 0.0 }\n    rotation { x: 0.0 y: 0.0 z: 0.0 w: 1.0 }\n    index: 0\n    count: 3\n  }\n  data: 0.225\n  data: 0.35\n  data: 0.15\n}\nlinear_damping: 0.2\nangular_damping: 0.6\nlocked_rotation: false\nbullet: false\n"
}
