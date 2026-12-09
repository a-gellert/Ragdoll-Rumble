embedded_components {
  id: "model"
  type: "model"
  data: "mesh: \"/builtins/assets/gltf/cube.gltf\"\nname: \"leg\"\nmaterials {\n  name: \"default\"\n  material: \"/builtins/materials/model.material\"\n  textures {\n    sampler: \"tex0\"\n    texture: \"/assets/textures/yellow.png\"\n  }\n}\n"
}
embedded_components {
  id: "co"
  type: "collisionobject"
  data: "collision_shape: \"\"\ntype: COLLISION_OBJECT_TYPE_DYNAMIC\nmass: 2.0\nfriction: 0.7\nrestitution: 0.0\ngroup: \"puppet\"\nmask: \"ground\"\nmask: \"prop\"\nembedded_collision_shape {\n  shapes {\n    shape_type: TYPE_BOX\n    position { x: 0.0 y: 0.0 z: 0.0 }\n    rotation { x: 0.0 y: 0.0 z: 0.0 w: 1.0 }\n    index: 0\n    count: 3\n  }\n  data: 0.1\n  data: 0.6\n  data: 0.1\n}\nlinear_damping: 0.1\nangular_damping: 0.3\nlocked_rotation: false\nbullet: false\n"
}
