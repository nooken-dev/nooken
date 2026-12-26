//! Negotiate the approved RGBA geometry, a browser-mappable file per buffer and timestamp metadata.

use std::io::Cursor;

use pipewire::{
    spa::{
        param::{
            ParamType,
            format::{FormatProperties, MediaSubtype, MediaType},
            video::VideoFormat,
        },
        pod::{ChoiceValue, Object, Pod, Property, Value, object, property, serialize::PodSerializer},
        sys,
        utils::{Choice, ChoiceEnum, ChoiceFlags, Fraction, Id, SpaTypes},
    },
    stream::{Stream, StreamFlags},
};

use crate::{Dimensions, Error};

/// The allocation callback receives a bit mask of acceptable transports.
pub(super) const MEMORY_FILE: u32 = 1 << sys::SPA_DATA_MemFd;

/// Build an owned SPA object that stays alive until the negotiation call returns.
struct Parameter(Vec<u8>);

impl Parameter {
    /// Encode using the native ABI expected by the installed `PipeWire` library.
    fn new(object: Object) -> Result<Self, Error> {
        let (encoded, _) = PodSerializer::serialize(Cursor::new(Vec::new()), &Value::Object(object)).map_err(|_| Error::Negotiation)?;
        Ok(Self(encoded.into_inner()))
    }

    /// Borrow the validated parameter without leaking its backing storage.
    fn pod(&self) -> Result<&Pod, Error> {
        Pod::from_bytes(&self.0).ok_or(Error::Negotiation)
    }
}

/// Input frames drive the graph, up to the portal's advertised 24 frames per second.
fn video(dimensions: Dimensions) -> Result<Parameter, Error> {
    let maximum = Fraction { num: 24, denom: 1 };
    Parameter::new(object!(
        SpaTypes::ObjectParamFormat,
        ParamType::EnumFormat,
        property!(FormatProperties::MediaType, Id, MediaType::Video),
        property!(FormatProperties::MediaSubtype, Id, MediaSubtype::Raw),
        property!(FormatProperties::VideoFormat, Id, VideoFormat::RGBA),
        property!(FormatProperties::VideoSize, Rectangle, dimensions.rectangle()),
        property!(FormatProperties::VideoFramerate, Fraction, Fraction { num: 0, denom: 1 }),
        property!(
            FormatProperties::VideoMaxFramerate,
            Choice,
            Range,
            Fraction,
            maximum,
            Fraction { num: 1, denom: 1 },
            maximum
        ),
    ))
}

/// Request two to four packed, independently mappable images.
fn buffers(dimensions: Dimensions) -> Result<Parameter, Error> {
    let count = ChoiceEnum::Range {
        default: 3,
        min: 2,
        max: 4,
    };
    let transport = ChoiceEnum::Flags {
        default: MEMORY_FILE.cast_signed(),
        flags: Vec::new(),
    };
    let choice = |value| Value::Choice(ChoiceValue::Int(Choice(ChoiceFlags::empty(), value)));
    Parameter::new(object!(
        SpaTypes::ObjectParamBuffers,
        ParamType::Buffers,
        Property::new(sys::SPA_PARAM_BUFFERS_buffers, choice(count)),
        Property::new(sys::SPA_PARAM_BUFFERS_blocks, Value::Int(1)),
        Property::new(sys::SPA_PARAM_BUFFERS_size, Value::Int(dimensions.bytes().cast_signed())),
        Property::new(sys::SPA_PARAM_BUFFERS_stride, Value::Int(dimensions.stride())),
        Property::new(sys::SPA_PARAM_BUFFERS_dataType, choice(transport)),
    ))
}

/// Request the native header size so both the sequence number and time fit.
fn header() -> Result<Parameter, Error> {
    let size = i32::try_from(size_of::<sys::spa_meta_header>()).map_err(|_| Error::Negotiation)?;
    Parameter::new(object!(
        SpaTypes::ObjectParamMeta,
        ParamType::Meta,
        Property::new(sys::SPA_PARAM_META_type, Value::Id(Id(sys::SPA_META_Header))),
        Property::new(sys::SPA_PARAM_META_size, Value::Int(size)),
    ))
}

/// Publish an output node that drives the graph and allocates its own shared memory.
pub(super) fn connect(stream: &Stream, dimensions: Dimensions) -> Result<(), Error> {
    let video = video(dimensions)?;
    let flags = StreamFlags::DRIVER | StreamFlags::ALLOC_BUFFERS;
    stream.connect(pipewire::spa::utils::Direction::Output, None, flags, &mut [video.pod()?])?;
    Ok(())
}

/// Advertise buffer requirements after the input port selected a format.
pub(super) fn negotiate(stream: &Stream, dimensions: Dimensions) -> Result<(), Error> {
    let buffers = buffers(dimensions)?;
    let header = header()?;
    stream.update_params(&mut [buffers.pod()?, header.pod()?])?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use pipewire::spa::pod::deserialize::PodDeserializer;

    use super::*;

    /// Decode the actual byte stream sent across the ABI.
    fn decode(encoded: &Parameter) -> Object {
        let (remaining, value) = PodDeserializer::deserialize_from::<Value>(encoded.pod().unwrap().as_bytes()).unwrap();
        assert_eq!(remaining, &[]);
        let Value::Object(object) = value else {
            panic!("expected a SPA object")
        };
        object
    }

    #[test]
    fn serialized_parameters_retain_the_capture_shape_and_transport() {
        let dimensions = Dimensions::new(640, 360).unwrap();
        let video = decode(&video(dimensions).unwrap());
        assert_eq!(video.id, ParamType::EnumFormat.as_raw());
        assert!(
            video
                .properties
                .contains(&property!(FormatProperties::VideoSize, Rectangle, dimensions.rectangle()))
        );
        assert!(
            video
                .properties
                .contains(&property!(FormatProperties::VideoFormat, Id, VideoFormat::RGBA))
        );
        assert!(video.properties.contains(&property!(
            FormatProperties::VideoFramerate,
            Fraction,
            Fraction { num: 0, denom: 1 }
        )));
        let maximum = Fraction { num: 24, denom: 1 };
        assert!(video.properties.contains(&property!(
            FormatProperties::VideoMaxFramerate,
            Choice,
            Range,
            Fraction,
            maximum,
            Fraction { num: 1, denom: 1 },
            maximum
        )));
        let buffers = decode(&buffers(dimensions).unwrap());
        assert_eq!(buffers.id, ParamType::Buffers.as_raw());
        let choice = |key, value| Property::new(key, Value::Choice(ChoiceValue::Int(Choice(ChoiceFlags::empty(), value))));
        assert!(buffers.properties.contains(&choice(
            sys::SPA_PARAM_BUFFERS_buffers,
            ChoiceEnum::Range {
                default: 3,
                min: 2,
                max: 4
            }
        )));
        assert!(buffers.properties.contains(&choice(
            sys::SPA_PARAM_BUFFERS_dataType,
            ChoiceEnum::Flags {
                default: 1 << sys::SPA_DATA_MemFd,
                flags: Vec::new()
            }
        )));
        assert!(
            buffers
                .properties
                .contains(&Property::new(sys::SPA_PARAM_BUFFERS_size, Value::Int(921_600)))
        );
        assert!(
            buffers
                .properties
                .contains(&Property::new(sys::SPA_PARAM_BUFFERS_stride, Value::Int(2560)))
        );
        let header = decode(&header().unwrap());
        assert_eq!(header.id, ParamType::Meta.as_raw());
        assert!(
            header
                .properties
                .contains(&Property::new(sys::SPA_PARAM_META_type, Value::Id(Id(sys::SPA_META_Header))))
        );
    }
}
