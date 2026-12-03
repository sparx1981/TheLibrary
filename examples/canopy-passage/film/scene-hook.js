let filmPose;

function placeFilmCamera({ shot, progress }) {
  const eased = progress * progress * (3 - 2 * progress);
  const fraction = THREE.MathUtils.lerp(progress, eased, .32);
  const [s, offset, eye, yaw, pitch, fov] = shot.from.map((start, index) =>
    THREE.MathUtils.lerp(start, shot.to[index], fraction)
  );
  const x = pathX(s) + offset;
  camera.position.set(x, ruins.floorAt(x, -s) + eye, -s);
  camera.fov = fov;
  camera.updateProjectionMatrix();
  if (shot.target) {
    const target = Array.isArray(shot.target[0])
      ? shot.target[0].map((start, index) => THREE.MathUtils.lerp(start, shot.target[1][index], fraction))
      : shot.target;
    camera.lookAt(...target);
  } else {
    const heading = -Math.atan2(pathX(s + 4) - pathX(s - 1), 5);
    camera.rotation.set(pitch, heading + yaw, 0, 'YXZ');
  }
  walker.pose.s = s;
}

window.canopyDriver = driver;
window.captureCanopy = pose => {
  filmPose = pose;
  nightSelected = Boolean(pose.shot.night);
  lightTransition = nightSelected ? 1 : 0;
  elapsed = 8 + pose.time;
  frame(last);
  return canvas.toDataURL('image/jpeg', .95);
};
